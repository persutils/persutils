import Foundation

struct Owned: Equatable, Sendable {
    private var shows: [URL: [Release]] = [:]
    private var unfiled: [Release] = []
    private(set) var seen = Seen()

    @concurrent static func read(_ folder: URL) async throws -> Owned {
        var owned = Owned()
        owned.unfiled = try releases(in: folder)
        for show in try Library.folders(in: folder) {
            if try Library.isShow(show) {
                let seasons = try Library.folders(in: show).filter { Library.number(of: $0) != nil }
                owned.shows[show] = try ([show] + seasons).flatMap(releases)
            } else {
                owned.unfiled += try releases(in: show)
            }
        }
        for release in owned.unfiled { owned.seen.add(release.season, release.numbers, of: release.show) }
        for (show, releases) in owned.shows {
            for release in releases { owned.seen.add(release.season, release.numbers, of: show.lastPathComponent) }
        }
        return owned
    }

    func holds(_ episode: Episode, _ history: History) -> Bool {
        let folders = folders(for: episode, history)
        if !folders.isEmpty, folders.allSatisfy({ shows[$0, default: []].contains(where: episode.isPart) }) { return true }
        return unfiled.contains { episode.isPart(of: $0) && episode.mayBelong(to: $0.show) }
    }

    func isNewShow(_ episode: Episode, _ history: History) -> Bool {
        folders(for: episode, history).isEmpty
    }

    func releases(_ history: History) -> [(folder: String, releases: [Release])] {
        var all = shows
        for release in unfiled {
            for folder in Library.matches(for: release.show, in: Array(shows.keys), history) { all[folder]?.append(release) }
        }
        return all.map { ($0.key.lastPathComponent, $0.value) }
            .sorted { $0.folder.localizedStandardCompare($1.folder) == .orderedAscending }
    }

    private func folders(for episode: Episode, _ history: History) -> Set<URL> {
        Set(episode.showNames.flatMap { name in
            Library.matches(for: name, in: Array(shows.keys), history).filter { folder in
                history.choice(for: name) != nil
                    || episode.showNames.allSatisfy { Library.isSameYear($0, folder.lastPathComponent) }
            }
        })
    }

    private static func releases(in folder: URL) throws -> [Release] {
        try FileManager.default
            .contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .filter(Video.isVideo)
            .compactMap { Video($0)?.release ?? Release("\(folder.lastPathComponent) \($0.lastPathComponent)") }
    }
}

extension Episode {
    func isPart(of release: Release) -> Bool {
        release.season == season && release.numbers.contains(number)
    }

    func mayBelong(to show: String) -> Bool {
        showNames.map(Release.key).contains(Release.key(show)) && showNames.allSatisfy { Library.isSameYear($0, show) }
    }
}
