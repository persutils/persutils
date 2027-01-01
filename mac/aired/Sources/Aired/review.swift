import Foundation
import Observation

@MainActor @Observable final class Review {
    var history = History.saved()
    var picker: ShowPicker?
    private(set) var tidy: Tidy?
    private(set) var isFiling = false
    private(set) var result: String?

    var count: Int { tidy.map { $0.episodes.count + $0.staying.count } ?? 0 }

    var isWaiting: Bool { tidy?.staying.contains { $0.reason == .changing } == true }

    @discardableResult func reload() async -> Bool {
        var latest: Tidy?
        if let shows = Folders.shows { latest = try? await Tidy.plan(for: shows, history: history) }
        guard latest != tidy else { return false }
        tidy = latest
        return true
    }

    func chooseShow(for file: URL) {
        guard let show = Video(file)?.release.show, let shows = Folders.shows else { return }
        let picker = ShowPicker(show: show, file: file.lastPathComponent, shows: shows)
        self.picker = picker
        Task { await picker.load() }
    }

    func confirmShow() {
        guard let picker else { return }
        Task {
            guard let folder = await picker.folder() else { return }
            history.choose(folder, for: picker.show)
            history.save()
            self.picker = nil
            await reload()
        }
    }

    func clearResult() {
        result = nil
    }

    func keep(_ copy: Tidy.Copy, of duplicate: Tidy.Duplicate) {
        guard !isFiling, let shows = Folders.shows else { return }
        isFiling = true
        result = nil
        Task {
            result = await Tidy.keep(copy, of: duplicate, in: shows, history: history).message
            await reload()
            isFiling = false
        }
    }

    func file(_ moves: [Tidy.Move]) {
        guard !isFiling, let shows = Folders.shows else { return }
        isFiling = true
        result = nil
        Task {
            let filed = await Tidy.file(moves, in: shows, history: history)
            result = Tidy.result(filing: moves.count, filed: filed)
            await reload()
            isFiling = false
        }
    }
}
