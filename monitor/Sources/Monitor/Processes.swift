import AppKit

struct ProcessMemory: Equatable {
    let name: String
    let bytes: UInt64
    var pid: pid_t = 0
}

enum Processes {
    static func topMemory(_ count: Int) -> [ProcessMemory] {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/top")
        task.arguments = ["-l", "1", "-o", "mem", "-n", "20", "-stats", "pid,mem,command"]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        let processes = parseMemory(String(decoding: data, as: UTF8.self))
        return grouped(processes.map(named), count: count)
    }

    static func named(_ process: ProcessMemory) -> ProcessMemory {
        guard let name = NSRunningApplication(processIdentifier: process.pid)?.localizedName else { return process }
        return ProcessMemory(name: name, bytes: process.bytes, pid: process.pid)
    }

    static func grouped(_ processes: [ProcessMemory], count: Int) -> [ProcessMemory] {
        let groups = Dictionary(grouping: processes, by: \.name).map { name, group in
            ProcessMemory(
                name: group.count > 1 ? "\(name) (\(group.count))" : name,
                bytes: group.reduce(0) { $0 + $1.bytes }
            )
        }
        return Array(groups.sorted { ($0.bytes, $1.name) > ($1.bytes, $0.name) }.prefix(count))
    }

    static func parseMemory(_ output: String) -> [ProcessMemory] {
        let lines = output.split(separator: "\n")
        guard let header = lines.lastIndex(where: { $0.split(separator: " ").first == "PID" }) else { return [] }
        return lines[(header + 1)...].compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 2)
            guard parts.count == 3, let pid = pid_t(parts[0].prefix(while: \.isNumber)), let size = bytes(parts[1])
            else { return nil }
            return ProcessMemory(name: parts[2].trimmingCharacters(in: .whitespaces), bytes: size, pid: pid)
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
