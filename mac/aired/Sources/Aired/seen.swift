import Foundation

struct Seen: Codable, Equatable, Sendable {
    private var years: [String: Set<String>] = [:]

    mutating func add(_ season: Int, _ numbers: ClosedRange<Int>, of show: String) {
        let year = Release.year(show) ?? ""
        for number in numbers {
            for name in [Release.key(show), History.folderCode(show)] {
                years[Self.code(name, season, number), default: []].insert(year)
            }
        }
    }

    mutating func add(_ other: Seen) {
        years.merge(other.years) { $0.union($1) }
    }

    func holds(_ episode: Episode, in folders: [String]) -> Bool {
        holds(episode.season, episode.number, of: episode.showNames, in: folders)
    }

    func holds(_ season: Int, _ number: Int, of shows: Set<String>, in folders: [String]) -> Bool {
        folders.contains { years[Self.code($0, season, number)]?.isEmpty == false }
            || shows.contains { name in
                years[Self.code(Release.key(name), season, number)]?.contains { Self.isPossible($0, for: shows) } == true
            }
    }

    mutating func remove(_ season: Int, _ number: Int, of shows: Set<String>, in folders: [String]) {
        for folder in folders { years[Self.code(folder, season, number)] = nil }
        for name in shows {
            let code = Self.code(Release.key(name), season, number)
            years[code] = years[code]?.filter { !Self.isPossible($0, for: shows) }
        }
    }

    private static func isPossible(_ year: String, for shows: Set<String>) -> Bool {
        year.isEmpty || shows.compactMap(Release.year).allSatisfy { $0 == year }
    }

    private static func code(_ name: String, _ season: Int, _ number: Int) -> String {
        History.code("\(name) \(season) \(number)")
    }
}
