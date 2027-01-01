import Foundation
import Observation

@MainActor @Observable final class Review {
    var history = History.saved()
    let pictures = Pictures()
    var picker: ShowPicker?
    var onChange: @MainActor () -> Void = {}
    private(set) var tidy: Tidy?
    private(set) var owned: Owned?
    private(set) var isFiling = false
    private(set) var result: String?
    private(set) var lookup: String?
    private var suggestions: Tidy.Suggestions = [:]
    private var isSuggesting = false

    var count: Int { tidy.map { $0.episodes.count + $0.staying.count } ?? 0 }

    var gaps: Gaps { owned?.gaps(history) ?? Gaps() }

    var isWaiting: Bool { tidy?.staying.contains { $0.reason == .changing } == true }

    func reload() async {
        var latest: (tidy: Tidy?, owned: Owned?)
        if let shows = Folders.shows {
            latest.owned = try? await Owned.read(shows)
            latest.tidy = try? await Tidy.plan(for: shows, history: history, suggestions: suggestions)
        }
        guard latest != (tidy, owned) else { return }
        if let found = latest.owned, found != owned {
            history.remember(found.seen)
            history.save()
        }
        (tidy, owned) = latest
        onChange()
    }

    func hide(_ gap: Gap) {
        history.hide(gap)
        history.save()
        onChange()
    }

    func showAgain(_ gap: Gap) {
        history.showAgain(gap)
        history.save()
        onChange()
    }

    func suggestShows() async {
        guard !isSuggesting else { return }
        isSuggesting = true
        defer { isSuggesting = false }
        await reload()
        lookup = nil
        let names = tidy?.newShows.sorted() ?? []
        guard !names.isEmpty else { return }
        lookup = "Looking for new shows on TMDB…"
        do throws(TMDBError) {
            for name in names {
                let found = try await TMDB.shows(named: name)
                suggestions[Release.fullKey(name)] = TMDB.exactMatch(for: name, in: found)
            }
            lookup = nil
        } catch {
            lookup = error.message
        }
        await reload()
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
            result = await Tidy.keep(copy, of: duplicate, in: shows, history: history, suggestions: suggestions).message
            await reload()
            isFiling = false
        }
    }

    func file(_ moves: [Tidy.Move]) {
        guard !isFiling, let shows = Folders.shows else { return }
        isFiling = true
        result = nil
        Task {
            let filed = await Tidy.file(moves, in: shows, history: history, suggestions: suggestions)
            history.choose(filed: moves)
            history.save()
            result = Tidy.result(filing: moves.count, filed: filed)
            await reload()
            isFiling = false
        }
    }
}
