import AppKit

private struct Counters {
    let received: UInt32
    let sent: UInt32
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let host = mach_host_self()
    private var previousTicks: [natural_t]?
    private var previousCounters: [String: Counters] = [:]
    private var previousTime: TimeInterval?
    private var disk: Int?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.behavior = [.removalAllowed, .terminationOnRemoval]
        item.isVisible = true
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

        let menu = NSMenu()
        menu.addItem(withTitle: "Quit Monitor", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu

        updateDisk()
        update()
        schedule(every: 2, tolerance: 0.5, #selector(update))
        schedule(every: 30, tolerance: 3, #selector(updateDisk))
    }

    private func schedule(every interval: TimeInterval, tolerance: TimeInterval, _ action: Selector) {
        let timer = Timer(timeInterval: interval, target: self, selector: action, userInfo: nil, repeats: true)
        timer.tolerance = tolerance
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func update() {
        let speed = networkSpeed()
        let network = "↑\(rate(speed?.up)) ↓\(rate(speed?.down))"
        item.button?.title = "\(network)  SSD \(percent(disk))  CPU \(percent(cpuUsed()))  MEM \(percent(memoryUsed()))"
    }

    @objc private func updateDisk() {
        disk = diskUsed()
    }

    private func percent(_ value: Int?) -> String {
        value.map { "\($0)%" } ?? "–"
    }

    private func rate(_ bytes: Double?) -> String {
        guard let bytes else { return "–" }
        return bytes < 1e6 ? "\(Int((bytes / 1e3).rounded()))K" : String(format: "%.1fM", bytes / 1e6)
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

    private func networkSpeed() -> (up: Double, down: Double)? {
        guard let counters = interfaceCounters() else { return nil }
        let time = ProcessInfo.processInfo.systemUptime
        defer {
            previousCounters = counters
            previousTime = time
        }
        guard let previousTime, time > previousTime else { return nil }

        func increase(_ new: UInt32, _ old: UInt32) -> Double {
            let difference = new &- old
            return difference < 1 << 31 ? Double(difference) : 0
        }

        var up = 0.0
        var down = 0.0
        for (name, new) in counters {
            guard let old = previousCounters[name] else { continue }
            up += increase(new.sent, old.sent)
            down += increase(new.received, old.received)
        }
        return (up / (time - previousTime), down / (time - previousTime))
    }

    private func diskUsed() -> Int? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity, total > 0,
              let available = values.volumeAvailableCapacityForImportantUsage
        else { return nil }
        return Int(((1 - Double(available) / Double(total)) * 100).rounded())
    }

    private func cpuUsed() -> Int? {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &load) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let ticks = [load.cpu_ticks.0, load.cpu_ticks.1, load.cpu_ticks.2, load.cpu_ticks.3]
        defer { previousTicks = ticks }
        guard let previousTicks else { return nil }

        let deltas = zip(ticks, previousTicks).map { Double($0 &- $1) }
        let total = deltas.reduce(0, +)
        guard total > 0 else { return nil }
        return Int(((total - deltas[Int(CPU_STATE_IDLE)]) / total * 100).rounded())
    }

    private func memoryUsed() -> Int? {
        var statistics = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &statistics) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let app = UInt64(statistics.internal_page_count) - UInt64(statistics.purgeable_count)
        let pages = app + UInt64(statistics.wire_count) + UInt64(statistics.compressor_page_count)
        let used = Double(pages) * Double(sysconf(_SC_PAGESIZE))
        return Int((used / Double(ProcessInfo.processInfo.physicalMemory) * 100).rounded())
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
