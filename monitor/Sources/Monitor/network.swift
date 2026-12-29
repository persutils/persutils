import AppKit

struct ProcessTraffic: Equatable {
    let name: String
    let down: UInt64
    let up: UInt64
    var pid: pid_t = 0
    var icon: NSImage? = nil
    var total: UInt64 { down + up }
}

enum Traffic {
    static func top(_ count: Int) -> [ProcessTraffic] {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        task.arguments = ["-P", "-n", "-d", "-L", "2", "-s", "1", "-x", "-J", "bytes_in,bytes_out"]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return grouped(parse(String(decoding: data, as: UTF8.self)).map(named), count: count)
    }

    static func named(_ process: ProcessTraffic) -> ProcessTraffic {
        guard let app = NSRunningApplication(processIdentifier: process.pid) else {
            let full = Processes.fullName(process.name, path: Processes.path(of: process.pid))
            let name = Processes.short(full)
            return ProcessTraffic(name: name, down: process.down, up: process.up, pid: process.pid)
        }
        let name = Processes.short(app.localizedName ?? process.name)
        return ProcessTraffic(name: name, down: process.down, up: process.up, pid: process.pid, icon: Processes.ownIcon(of: app))
    }

    static func grouped(_ processes: [ProcessTraffic], count: Int) -> [ProcessTraffic] {
        let active = processes.filter { $0.total > 0 }
        let groups = Dictionary(grouping: active, by: \.name).map { name, group in
            ProcessTraffic(
                name: group.count > 1 ? "\(name) (\(group.count))" : name,
                down: group.reduce(0) { $0 + $1.down },
                up: group.reduce(0) { $0 + $1.up },
                icon: group.compactMap(\.icon).first
            )
        }
        return Array(groups.sorted { ($0.total, $1.name) > ($1.total, $0.name) }.prefix(count))
    }

    static func parse(_ output: String) -> [ProcessTraffic] {
        let lines = output.split(separator: "\n")
        guard let header = lines.lastIndex(where: { $0.contains("bytes_in") }) else { return [] }
        return lines[(header + 1)...].compactMap { line in
            let fields = line.split(separator: ",")
            guard fields.count == 3, let dot = fields[0].lastIndex(of: "."),
                  let pid = pid_t(fields[0][dot...].dropFirst()),
                  let down = UInt64(fields[1]), let up = UInt64(fields[2])
            else { return nil }
            return ProcessTraffic(name: String(fields[0][..<dot]), down: down, up: up, pid: pid)
        }
    }

    static func text(_ bytes: UInt64) -> String {
        Calculations.rateText(Double(bytes))
    }
}

struct NetworkSampler {
    private struct Counters {
        let received: UInt32
        let sent: UInt32
    }

    private var previousCounters: [String: Counters] = [:]
    private var previousTime: TimeInterval?

    mutating func speed() -> (up: Double, down: Double)? {
        guard let counters = interfaceCounters() else { return nil }
        let time = ProcessInfo.processInfo.systemUptime
        defer {
            previousCounters = counters
            previousTime = time
        }
        guard let previousTime, time > previousTime else { return nil }

        var up = 0.0
        var down = 0.0
        for (name, new) in counters {
            guard let old = previousCounters[name] else { continue }
            up += Calculations.counterIncrease(new.sent, old.sent)
            down += Calculations.counterIncrease(new.received, old.received)
        }
        return (up / (time - previousTime), down / (time - previousTime))
    }

    private func interfaceCounters() -> [String: Counters]? {
        let ethernet: UInt8 = 6
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }

        var counters: [String: Counters] = [:]
        var cursor = list
        while let entry = cursor?.pointee {
            cursor = entry.ifa_next
            guard entry.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                  let data = entry.ifa_data?.assumingMemoryBound(to: if_data.self).pointee,
                  data.ifi_type == ethernet
            else { continue }
            counters[String(cString: entry.ifa_name)] = Counters(received: data.ifi_ibytes, sent: data.ifi_obytes)
        }
        return counters
    }
}

private final class TrafficRow: NSView {
    private let labels = (0..<3).map { _ in NSTextField(labelWithString: "") }
    private let icon = NSImageView(frame: NSRect(x: 14, y: 3, width: 16, height: 16))

    init(color: NSColor = .labelColor) {
        super.init(frame: NSRect(x: 0, y: 0, width: 260, height: 22))
        let columns: [(x: CGFloat, width: CGFloat)] = [(36, 126), (162, 42), (204, 42)]
        for (label, column) in zip(labels, columns) {
            label.frame = NSRect(x: column.x, y: 3, width: column.width, height: 17)
            label.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            label.textColor = color
            label.alignment = .right
            addSubview(label)
        }
        labels[0].alignment = .left
        labels[0].font = .menuFont(ofSize: 0)
        labels[0].lineBreakMode = .byTruncatingMiddle
        addSubview(icon)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ name: String, _ down: String, _ up: String, icon image: NSImage? = nil) {
        icon.image = image
        for (label, text) in zip(labels, [name, down, up]) {
            label.stringValue = text
        }
    }

    func menuItem() -> NSMenuItem {
        let item = NSMenuItem()
        item.view = self
        return item
    }
}

final class NetworkMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu()
    private lazy var graph = GraphView("Network speed, last 2 minutes")
    private var received: [Int] = []
    private var sent: [Int] = []
    private lazy var download = InfoRow("Download", indented: true)
    private lazy var upload = InfoRow("Upload", indented: true)
    private let dots = [CPUMenu.dot(.systemBlue), CPUMenu.dot(.systemRed, "square.fill")]
    private lazy var header = TrafficRow(color: .secondaryLabelColor)
    private lazy var processRows = (0..<5).map { _ in TrafficRow() }
    private var timer: Timer?
    private var loading = false

    override init() {
        super.init()
        menu.addItem(graph.menuItem())
        menu.addItem(download.menuItem())
        menu.addItem(upload.menuItem())
        menu.addItem(.separator())
        header.show("", "↓", "↑")
        menu.addItem(header.menuItem())
        processRows.forEach { menu.addItem($0.menuItem()) }
        menu.addItem(.separator())
        menu.addItem(ActivityMonitor.menuItem())
        menu.delegate = self
    }

    func show(down: Double?, up: Double?) {
        download.show("Download", Calculations.rateText(down), icon: dots[0])
        upload.show("Upload", Calculations.rateText(up), icon: dots[1])
        guard let down, let up else { return }
        received = Calculations.history(received, adding: Int(down), limit: GraphView.samples)
        sent = Calculations.history(sent, adding: Int(up), limit: GraphView.samples)
        if timer != nil { graph.show(up: sent, down: received) }
    }

    func clearHistory() {
        received = []
        sent = []
    }

    func menuWillOpen(_ menu: NSMenu) {
        processRows.forEach { $0.show("…", "", "") }
        graph.show(up: sent, down: received)
        refresh()
        let timer = Timer(timeInterval: 10, target: self, selector: #selector(refresh), userInfo: nil, repeats: true)
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func menuDidClose(_ menu: NSMenu) {
        timer?.invalidate()
        timer = nil
    }

    @objc private func refresh() {
        guard !loading else { return }
        loading = true
        let count = processRows.count
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let processes = Traffic.top(count)
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated { self?.show(processes) }
            }
        }
    }

    private func show(_ processes: [ProcessTraffic]) {
        loading = false
        for (index, row) in processRows.enumerated() {
            guard index < processes.count else {
                row.show("–", "", "")
                continue
            }
            let process = processes[index]
            row.show(
                process.name, Traffic.text(process.down), Traffic.text(process.up), icon: process.icon)
        }
    }
}
