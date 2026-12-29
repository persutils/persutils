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

final class CPUMenu: UsageMenu {
    private static let names = ["User", "System", "Idle"]
    private var history: [Int] = []
    private var systemHistory: [Int] = []
    private let dots = [CPUMenu.dot(.systemBlue), CPUMenu.dot(.systemRed, "square.fill"), nil]
    private var shares: [Int?] = [nil, nil, nil]

    init() {
        super.init(graph: "CPU use, last 2 minutes", names: Self.names, processes: { Processes.topCPU($0) }) {
            String(format: "%.1f%%", Double($0) / 10)
        }
    }

    static func dot(_ color: NSColor, _ symbol: String = "circle.fill") -> NSImage? {
        let size = NSImage.SymbolConfiguration(pointSize: 8, weight: .regular)
        return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(size.applying(.init(paletteColors: [color])))
    }

    func record(_ shares: [Int?]) {
        self.shares = shares
        if isOpen { showValues() }
        guard let user = shares[0], let system = shares[1] else { return }
        history = Calculations.history(history, adding: user + system, limit: GraphView.samples)
        systemHistory = Calculations.history(systemHistory, adding: system, limit: GraphView.samples)
        if isOpen { showGraph() }
    }

    func clearHistory() {
        history = []
        systemHistory = []
        shares = [nil, nil, nil]
    }

    override func preload() {
        clearProcesses()
        super.preload()
    }

    override func showGraph() {
        graph.show(history, lower: systemHistory)
    }

    override func showValues() {
        for (index, share) in shares.enumerated() {
            rows[index].show(Self.names[index], Calculations.percentText(share), icon: dots[index])
        }
    }
}
