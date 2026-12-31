import Foundation
import Observation

@MainActor @Observable final class Review {
    private(set) var tidy: Tidy?
    private(set) var isFiling = false
    private(set) var problem: String?

    var count: Int { tidy.map { $0.episodes.count + $0.staying.count } ?? 0 }

    var isWaiting: Bool { tidy?.staying.contains { $0.reason == .changing } == true }

    @discardableResult func reload() async -> Bool {
        var latest: Tidy?
        if let shows = Folders.shows { latest = try? await Tidy.plan(for: shows, history: History.saved()) }
        guard latest != tidy else { return false }
        tidy = latest
        return true
    }

    func file(_ move: Tidy.Move) {
        guard !isFiling, let shows = Folders.shows else { return }
        isFiling = true
        problem = nil
        Task {
            let filed = try? await Tidy.file([move], in: shows, history: History.saved())
            if filed != 1 { problem = "“\(move.source.lastPathComponent)” wasn’t filed. It changed, or it couldn’t be moved." }
            await reload()
            isFiling = false
        }
    }
}
