import AppKit

@MainActor class UsageMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu()
    let graph: GraphView
    let rows: [InfoRow]
    private lazy var processRows = (0..<5).map { _ in InfoRow("…", indented: true) }
    private let topProcesses: @Sendable (Int) -> [ProcessUsage]?
    private let amountText: (UInt64) -> String
    private var timer: Timer?
    private var loading = false
    private var ticks = 0

    var isOpen: Bool { timer != nil }

    init(
        graph label: String, names: [String], processes: @escaping @Sendable (Int) -> [ProcessUsage]?,
        amount: @escaping (UInt64) -> String
    ) {
        graph = GraphView(label)
        rows = names.map { InfoRow($0, indented: true) }
        topProcesses = processes
        amountText = amount
        super.init()
        menu.addItem(graph.menuItem())
        rows.forEach { menu.addItem($0.menuItem()) }
        menu.addItem(.separator())
        processRows.forEach { menu.addItem($0.menuItem()) }
        menu.addItem(.separator())
        menu.addItem(ActivityMonitor.menuItem())
        menu.delegate = self
    }

    func showGraph() {}

    func showValues() {}

    func preload() {
        refreshProcesses()
    }

    func clearProcesses() {
        processRows.forEach { $0.show("…", "") }
    }

    func menuWillOpen(_ menu: NSMenu) {
        ticks = 0
        showGraph()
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
        showValues()
        if ticks % 5 == 0 { refreshProcesses() }
        ticks += 1
    }

    private func refreshProcesses() {
        guard !loading else { return }
        loading = true
        let count = processRows.count
        let load = topProcesses
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let processes = load(count)
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated { self?.show(processes) }
            }
        }
    }

    private func show(_ found: [ProcessUsage]?) {
        loading = false
        let processes = found ?? []
        for (index, row) in processRows.enumerated() {
            guard index < processes.count else {
                row.show(found == nil && index == 0 ? "Unavailable" : "–", "")
                continue
            }
            let process = processes[index]
            row.show(process.name, amountText(process.amount), icon: process.icon)
        }
    }
}
