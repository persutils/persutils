import Foundation

struct ProcessMemory: Equatable {
    let name: String
    let bytes: UInt64
}

enum Processes {
    static func topMemory(_ count: Int) -> [ProcessMemory] {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/top")
        task.arguments = ["-l", "1", "-o", "mem", "-n", "\(count)", "-stats", "mem,command"]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return parseMemory(String(decoding: data, as: UTF8.self))
    }

    static func parseMemory(_ output: String) -> [ProcessMemory] {
        let lines = output.split(separator: "\n")
        guard let header = lines.lastIndex(where: { $0.split(separator: " ").first == "MEM" }) else { return [] }
        return lines[(header + 1)...].compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 1)
            guard parts.count == 2, let size = bytes(parts[0]) else { return nil }
            return ProcessMemory(name: parts[1].trimmingCharacters(in: .whitespaces), bytes: size)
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
