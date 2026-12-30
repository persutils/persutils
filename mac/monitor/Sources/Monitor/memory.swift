import AppKit

struct Memory {
    let app: UInt64
    let wired: UInt64
    let compressed: UInt64
    let total = ProcessInfo.processInfo.physicalMemory

    var used: UInt64 { app + wired + compressed }
    var available: UInt64 { total > used ? total - used : 0 }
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
        app = UInt64(max(Int64(statistics.internal_page_count) - Int64(statistics.purgeable_count), 0)) * page
        wired = UInt64(statistics.wire_count) * page
        compressed = UInt64(statistics.compressor_page_count) * page
    }
}

final class MemoryMenu: UsageMenu {
    private static let names = ["Pressure", "App", "Wired", "Compressed", "Available", "Swap"]
    private let host: host_t
    private var history: [Int] = []

    init(host: host_t) {
        self.host = host
        super.init(
            graph: "Memory used, last 2 minutes", names: Self.names, processes: { Processes.topMemory($0) },
            amount: Calculations.memoryText)
    }

    func record(_ value: Int?) {
        guard let value else { return }
        history = Calculations.history(history, adding: value, limit: GraphView.samples)
        if isOpen { showGraph() }
    }

    func clearHistory() {
        history = []
    }

    override func showGraph() {
        graph.show(history)
    }

    override func showValues() {
        let memory = Memory(host: host)
        let swap = swapUsage()
        let values = [
            pressure(),
            gigabytes(memory?.app),
            gigabytes(memory?.wired),
            gigabytes(memory?.compressed),
            gigabytes(memory?.available),
            swap.map { "\(gigabytes($0.used)) of \(gigabytes($0.total))" } ?? "–",
        ]
        for (index, value) in values.enumerated() {
            rows[index].show(Self.names[index], value)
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
