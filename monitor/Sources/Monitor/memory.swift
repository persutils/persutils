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

final class MemoryMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu()
    private let host: host_t
    private let rows = ["App", "Wired", "Compressed", "Free", "Swap"].map {
        (name: $0, item: NSMenuItem(title: $0, action: nil, keyEquivalent: ""))
    }
    private let processRows = (0..<5).map { _ in NSMenuItem(title: "…", action: nil, keyEquivalent: "") }
    private var timer: Timer?
    private var loading = false
    private var ticks = 0

    init(host: host_t) {
        self.host = host
        super.init()
        rows.forEach { menu.addItem($0.item) }
        menu.addItem(.separator())
        processRows.forEach { menu.addItem($0) }
        menu.delegate = self
    }

    func menuWillOpen(_ menu: NSMenu) {
        ticks = 0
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
            gigabytes(memory?.app),
            gigabytes(memory?.wired),
            gigabytes(memory?.compressed),
            gigabytes(memory?.free),
            swap.map { "\(gigabytes($0.used)) of \(gigabytes($0.total))" } ?? "–",
        ]
        for (row, value) in zip(rows, values) {
            row.item.attributedTitle = aligned(row.name, value)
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

    private func show(_ processes: [ProcessMemory]) {
        loading = false
        for (index, item) in processRows.enumerated() {
            guard index < processes.count else {
                item.attributedTitle = aligned("–", "")
                continue
            }
            let process = processes[index]
            item.attributedTitle = aligned(process.name, Calculations.memoryText(process.bytes))
        }
    }

    private func swapUsage() -> (used: UInt64, total: UInt64)? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        return (usage.xsu_used, usage.xsu_total)
    }

    private func gigabytes(_ bytes: UInt64?) -> String {
        bytes.map { String(format: "%.1f GB", Double($0) / 1_073_741_824) } ?? "–"
    }

    private func aligned(_ name: String, _ value: String) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .right, location: 220)]
        return NSAttributedString(string: "\(name)\t\(value)", attributes: [
            .paragraphStyle: style,
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
            .foregroundColor: NSColor.labelColor,
        ])
    }
}
