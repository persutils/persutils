import AppKit

struct Memory {
    let app: UInt64
    let wired: UInt64
    let compressed: UInt64
    let total = ProcessInfo.processInfo.physicalMemory

    var used: UInt64 { app + wired + compressed }
    var free: UInt64 { total > used ? total - used : 0 }
    var percentUsed: Int? { Calculations.percent(Double(used), of: Double(total)) }

    init?(host: host_t) {
        var statistics = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &statistics) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let page = UInt64(sysconf(_SC_PAGESIZE))
        app = (UInt64(statistics.internal_page_count) - UInt64(statistics.purgeable_count)) * page
        wired = UInt64(statistics.wire_count) * page
        compressed = UInt64(statistics.compressor_page_count) * page
    }
}

final class InfoRow: NSView {
    private let name = NSTextField(labelWithString: "")
    private let value = NSTextField(labelWithString: "")
    private let icon = NSImageView(frame: NSRect(x: 14, y: 3, width: 16, height: 16))

    init(_ title: String, indented: Bool = false) {
        super.init(frame: NSRect(x: 0, y: 0, width: 260, height: 22))
        name.frame = NSRect(x: indented ? 36 : 14, y: 3, width: indented ? 148 : 170, height: 17)
        name.lineBreakMode = .byTruncatingMiddle
        value.frame = NSRect(x: 116, y: 3, width: 130, height: 17)
        value.alignment = .right
        name.font = .menuFont(ofSize: 0)
        value.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        addSubview(icon)
        addSubview(name)
        addSubview(value)
        show(title, "")
    }

    required init?(coder: NSCoder) { nil }

    func show(_ title: String, _ text: String, icon image: NSImage? = nil) {
        icon.image = image
        name.stringValue = title
        value.stringValue = text
    }

    func menuItem() -> NSMenuItem {
        let item = NSMenuItem()
        item.view = self
        return item
    }
}

final class MemoryMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu()
    private let host: host_t
    private let names = ["Pressure", "App", "Wired", "Compressed", "Free", "Swap"]
    private lazy var graph = GraphView("Memory used, last 2 minutes")
    private var history: [Int] = []
    private lazy var rows = names.map { InfoRow($0, indented: true) }
    private lazy var processRows = (0..<5).map { _ in InfoRow("…", indented: true) }
    private var timer: Timer?
    private var loading = false
    private var ticks = 0

    init(host: host_t) {
        self.host = host
        super.init()
        menu.addItem(graph.menuItem())
        rows.forEach { menu.addItem($0.menuItem()) }
        menu.addItem(.separator())
        processRows.forEach { menu.addItem($0.menuItem()) }
        menu.addItem(.separator())
        menu.addItem(ActivityMonitor.menuItem())
        menu.delegate = self
    }

    func record(_ value: Int?) {
        guard let value else { return }
        history = Calculations.history(history, adding: value, limit: GraphView.samples)
        if timer != nil { graph.show(history) }
    }

    func clearHistory() {
        history = []
    }

    func preload() {
        refreshProcesses()
    }

    func menuWillOpen(_ menu: NSMenu) {
        ticks = 0
        graph.show(history)
        refresh()
        let timer = Timer(timeInterval: 2, target: self, selector: #selector(refresh), userInfo: nil, repeats: true)
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func menuDidClose(_ menu: NSMenu) {
        timer?.invalidate()
        timer = nil
    }

    @objc private func refresh() {
        let memory = Memory(host: host)
        let swap = swapUsage()
        let values = [
            pressure(),
            gigabytes(memory?.app),
            gigabytes(memory?.wired),
            gigabytes(memory?.compressed),
            gigabytes(memory?.free),
            swap.map { "\(gigabytes($0.used)) of \(gigabytes($0.total))" } ?? "–",
        ]
        for (index, value) in values.enumerated() {
            rows[index].show(names[index], value)
        }
        if ticks % 5 == 0 { refreshProcesses() }
        ticks += 1
    }

    private func refreshProcesses() {
        guard !loading else { return }
        loading = true
        let count = processRows.count
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let processes = Processes.topMemory(count)
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated { self?.show(processes) }
            }
        }
    }

    private func show(_ processes: [ProcessUsage]) {
        loading = false
        for (index, row) in processRows.enumerated() {
            guard index < processes.count else {
                row.show("–", "")
                continue
            }
            let process = processes[index]
            row.show(process.name, Calculations.memoryText(process.amount), icon: process.icon)
        }
    }

    private func swapUsage() -> (used: UInt64, total: UInt64)? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        return (usage.xsu_used, usage.xsu_total)
    }

    private func pressure() -> String {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else {
            return "Unavailable"
        }
        return [1: "Normal", 2: "Warning", 4: "Critical"][level] ?? "Unavailable"
    }

    private func gigabytes(_ bytes: UInt64?) -> String {
        bytes.map { String(format: "%.1f GB", Double($0) / 1_073_741_824) } ?? "–"
    }
}
