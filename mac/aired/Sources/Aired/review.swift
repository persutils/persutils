import Foundation
import Observation

@MainActor @Observable final class Review {
    private(set) var tidy: Tidy?
    private(set) var isFiling = false
    private(set) var result: String?

    var count: Int { tidy.map { $0.episodes.count + $0.staying.count } ?? 0 }

    var isWaiting: Bool { tidy?.staying.contains { $0.reason == .changing } == true }

    @discardableResult func reload() async -> Bool {
        var latest: Tidy?
        if let shows = Folders.shows { latest = try? await Tidy.plan(for: shows, history: History.saved()) }
        guard latest != tidy else { return false }
        tidy = latest
        return true
    }

    func clearResult() {
        result = nil
    }

    func file(_ moves: [Tidy.Move]) {
        guard !isFiling, let shows = Folders.shows else { return }
        isFiling = true
        result = nil
        Task {
            let filed = await Tidy.file(moves, in: shows, history: History.saved())
            result = Tidy.result(filing: moves.count, filed: filed)
            await reload()
            isFiling = false
        }
    }
}
