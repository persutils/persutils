import AppKit

enum CPU {
    static func ticks(host: host_t) -> [natural_t]? {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &load) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return [load.cpu_ticks.0, load.cpu_ticks.1, load.cpu_ticks.2, load.cpu_ticks.3]
    }
}

final class ActivityMonitor: NSObject {
    private static let shared = ActivityMonitor()

    static func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Open Activity Monitor", action: #selector(ActivityMonitor.launch), keyEquivalent: "")
        item.target = shared
        return item
    }

    @objc private func launch() {
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") else { return }
        workspace.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}

final class CPUMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu()
    private let host: host_t
    private let names = ["User", "System", "Idle"]
    private lazy var graph = GraphView("CPU use, last 2 minutes")
    private var history: [Int] = []
    private var systemHistory: [Int] = []
    private lazy var rows = names.map { InfoRow($0, indented: true) }
    private let dots = [CPUMenu.dot(.systemBlue), CPUMenu.dot(.systemRed, "square.fill"), nil]
    private lazy var processRows = (0..<5).map { _ in InfoRow("…", indented: true) }
    private var previous: [natural_t]?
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

    static func dot(_ color: NSColor, _ symbol: String = "circle.fill") -> NSImage? {
        let size = NSImage.SymbolConfiguration(pointSize: 8, weight: .regular)
        return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(size.applying(.init(paletteColors: [color])))
    }

    func record(_ shares: [Int?]) {
        guard let user = shares[0], let system = shares[1] else { return }
        history = Calculations.history(history, adding: user + system, limit: GraphView.samples)
        systemHistory = Calculations.history(systemHistory, adding: system, limit: GraphView.samples)
        if timer != nil { graph.show(history, lower: systemHistory) }
    }

    func clearHistory() {
        history = []
        systemHistory = []
    }

    func preload() {
        previous = CPU.ticks(host: host)
        processRows.forEach { $0.show("…", "") }
        refreshProcesses()
    }

    func menuWillOpen(_ menu: NSMenu) {
        ticks = 0
        graph.show(history, lower: systemHistory)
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
        let current = CPU.ticks(host: host)
        var shares: [Int?] = [nil, nil, nil]
        if let current, let previous { shares = Calculations.cpuShares(ticks: current, previous: previous) }
        previous = current
        for (index, share) in shares.enumerated() {
            rows[index].show(names[index], Calculations.percentText(share), icon: dots[index])
        }
        if ticks % 5 == 0 { refreshProcesses() }
        ticks += 1
    }

    private func refreshProcesses() {
        guard !loading else { return }
        loading = true
        let count = processRows.count
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let processes = Processes.topCPU(count)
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
            row.show(
                process.name, String(format: "%.1f%%", Double(process.amount) / 10), icon: process.icon)
        }
    }
}
