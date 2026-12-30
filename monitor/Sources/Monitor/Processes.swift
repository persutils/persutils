import AppKit

protocol ProcessEntry {
    var name: String { get set }
    var pid: pid_t { get set }
    var icon: NSImage? { get set }
    var amount: UInt64 { get }
    mutating func add(_ other: Self)
}

struct ProcessUsage: ProcessEntry, Equatable {
    var name: String
    var amount: UInt64
    var pid: pid_t = 0
    var icon: NSImage? = nil

    mutating func add(_ other: ProcessUsage) {
        amount += other.amount
    }
}

enum Processes {
    static func topMemory(_ count: Int) -> [ProcessUsage]? {
        top(count, ["-l", "1", "-o", "mem", "-stats", "pid,mem,command"], parseMemory)
    }

    static func topCPU(_ count: Int) -> [ProcessUsage]? {
        top(count, ["-l", "2", "-s", "1", "-o", "cpu", "-stats", "pid,cpu,command"], parseCPU)
    }

    private static func top(
        _ count: Int, _ arguments: [String], _ parse: (String) -> [ProcessUsage]
    ) -> [ProcessUsage]? {
        guard let result = output(of: "/usr/bin/top", arguments + ["-n", "20"]) else { return nil }
        let processes = parse(result.text)
        guard !processes.isEmpty else { return nil }
        return grouped(processes.filter { $0.pid != result.pid }.map(named), count: count)
    }

    static func output(of tool: String, _ arguments: [String]) -> (text: String, pid: pid_t)? {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: tool)
        task.arguments = arguments
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return (String(decoding: data, as: UTF8.self), task.processIdentifier)
    }

    static func named<Entry: ProcessEntry>(_ process: Entry) -> Entry {
        var named = process
        (named.name, named.icon) = identity(process.name, pid: process.pid)
        return named
    }

    static func identity(_ name: String, pid: pid_t) -> (name: String, icon: NSImage?) {
        guard let app = NSRunningApplication(processIdentifier: pid) else {
            return (short(fullName(name, path: path(of: pid))), nil)
        }
        return (short(app.localizedName ?? name), ownIcon(of: app))
    }

    private static func path(of pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }

    static func fullName(_ name: String, path: String?) -> String {
        guard let last = path?.split(separator: "/").last, last.hasPrefix(name) else { return name }
        return String(last)
    }

    static func short(_ name: String) -> String {
        let prefix = "com.apple."
        return name.hasPrefix(prefix) && name != prefix ? String(name.dropFirst(prefix.count)) : name
    }

    private static func ownIcon(of app: NSRunningApplication) -> NSImage? {
        guard let url = app.bundleURL, let bundle = Bundle(url: url),
              ["CFBundleIconName", "CFBundleIconFile"].contains(where: { bundle.object(forInfoDictionaryKey: $0) != nil })
        else { return nil }
        return app.icon
    }

    static func grouped<Entry: ProcessEntry>(_ processes: [Entry], count: Int) -> [Entry] {
        let groups = Dictionary(grouping: processes, by: \.name).map { name, group in
            var merged = group[0]
            group.dropFirst().forEach { merged.add($0) }
            merged.name = group.count > 1 ? "\(name) (\(group.count))" : name
            merged.pid = 0
            merged.icon = group.compactMap(\.icon).first
            return merged
        }
        return Array(groups.sorted { ($0.amount, $1.name) > ($1.amount, $0.name) }.prefix(count))
    }

    static func parseMemory(_ output: String) -> [ProcessUsage] {
        parse(output, amount: bytes)
    }

    static func parseCPU(_ output: String) -> [ProcessUsage] {
        parse(output) { text in Double(text).map { UInt64(($0 * 10).rounded()) } }
    }

    private static func parse(_ output: String, amount: (Substring) -> UInt64?) -> [ProcessUsage] {
        let lines = output.split(separator: "\n")
        guard let header = lines.lastIndex(where: { $0.split(separator: " ").first == "PID" }) else { return [] }
        return lines[(header + 1)...].compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 2)
            guard parts.count == 3, let pid = pid_t(parts[0].prefix(while: \.isNumber)), let value = amount(parts[1])
            else { return nil }
            return ProcessUsage(name: parts[2].trimmingCharacters(in: .whitespaces), amount: value, pid: pid)
        }
    }

    private static func bytes(_ text: Substring) -> UInt64? {
        let units: [Character: Double] = ["B": 1, "K": 1024, "M": 1_048_576, "G": 1_073_741_824]
        let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: "+-"))
        guard let unit = trimmed.last, let scale = units[unit], let value = Double(trimmed.dropLast())
        else { return nil }
        return UInt64(value * scale)
    }
}
