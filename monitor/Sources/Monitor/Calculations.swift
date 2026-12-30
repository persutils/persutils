import Foundation

enum Calculations {
    static func percent(_ part: Double, of whole: Double) -> Int? {
        whole > 0 ? Int((part / whole * 100).rounded()) : nil
    }

    static func diskUsedPercent(total: Int, available: Int64) -> Int? {
        percent(Double(total) - Double(available), of: Double(total))
    }

    static func cpuUsedPercent(ticks: [UInt32], previous: [UInt32], idle: Int) -> Int? {
        let deltas = zip(ticks, previous).map { Double($0 &- $1) }
        let total = deltas.reduce(0, +)
        return percent(total - deltas[idle], of: total)
    }

    static func cpuShares(ticks: [UInt32], previous: [UInt32]) -> [Int?] {
        let deltas = zip(ticks, previous).map { Double($0 &- $1) }
        let total = deltas.reduce(0, +)
        let user = deltas[Int(CPU_STATE_USER)] + deltas[Int(CPU_STATE_NICE)]
        return [user, deltas[Int(CPU_STATE_SYSTEM)], deltas[Int(CPU_STATE_IDLE)]].map { percent($0, of: total) }
    }

    static func counterIncrease(_ new: UInt32, _ old: UInt32) -> Double {
        let difference = new &- old
        return difference < 1 << 31 ? Double(difference) : 0
    }

    static func memoryText(_ bytes: UInt64) -> String {
        bytes < 1 << 30 ? "\(bytes >> 20) MB" : String(format: "%.1f GB", Double(bytes) / 1_073_741_824)
    }

    static func storageText(_ bytes: Int64?) -> String {
        bytes.map { String(format: "%.0f GB", Double($0) / 1e9) } ?? "–"
    }

    static func history(_ values: [Int], adding value: Int, limit: Int) -> [Int] {
        Array((values + [value]).suffix(limit))
    }

    static func graphPeak(_ up: [Int], _ down: [Int]) -> Int {
        max(up.max() ?? 0, down.max() ?? 0, 10_000)
    }

    static func percentText(_ value: Int?) -> String {
        value.map { "\($0)%" } ?? "–"
    }

    static func rateText(_ bytes: Double?) -> String {
        guard let bytes else { return "–" }
        if bytes < 999_500 { return "\(Int((bytes / 1e3).rounded()))K" }
        return String(format: bytes < 9.95e6 ? "%.1fM" : "%.0fM", bytes / 1e6)
    }
}
