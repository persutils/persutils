import Foundation

struct Seen: Codable, Equatable, Sendable {
    private var years: [String: Set<String>] = [:]

    mutating func add(_ release: Release, of show: String) {
        let year = Release.year(show) ?? ""
        for number in release.numbers {
            for name in [Release.key(show), History.folderCode(show)] {
                years[Self.code(name, release.season, number), default: []].insert(year)
            }
        }
    }

    mutating func add(_ other: Seen) {
        years.merge(other.years) { $0.union($1) }
    }

    func holds(_ episode: Episode, in folders: [String]) -> Bool {
        folders.contains { years[Self.code($0, episode)]?.isEmpty == false }
            || episode.showNames.contains { name in
                years[Self.code(Release.key(name), episode)]?.contains { Self.isPossible($0, for: episode) } == true
            }
    }

    mutating func remove(_ episode: Episode, in folders: [String]) {
        for folder in folders { years[Self.code(folder, episode)] = nil }
        for name in episode.showNames {
            let code = Self.code(Release.key(name), episode)
            years[code] = years[code]?.filter { !Self.isPossible($0, for: episode) }
        }
    }

    private static func isPossible(_ year: String, for episode: Episode) -> Bool {
        year.isEmpty || episode.showNames.compactMap(Release.year).allSatisfy { $0 == year }
    }

    private static func code(_ name: String, _ episode: Episode) -> String {
        code(name, episode.season, episode.number)
    }

    private static func code(_ name: String, _ season: Int, _ number: Int) -> String {
        History.code("\(name) \(season) \(number)")
    }
}
