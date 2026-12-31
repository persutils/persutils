import Foundation

struct Seen: Codable, Equatable, Sendable {
    private var years: [String: Set<String>] = [:]

    mutating func add(_ release: Release, of show: String) {
        let year = Release.year(show) ?? ""
        let id = show.firstMatch(of: /\[tmdbid-(\d+)\]/).flatMap { Int($0.1) }
        for number in release.numbers {
            for code in Self.codes([show], id, release.season, number) {
                years[code, default: []].insert(year)
            }
        }
    }

    mutating func add(_ other: Seen) {
        years.merge(other.years) { $0.union($1) }
    }

    func holds(_ episode: Episode, id: Int?) -> Bool {
        Self.codes(episode.showNames, id, episode.season, episode.number).contains { code in
            years[code]?.contains { Self.isPossible($0, for: episode) } == true
        }
    }

    mutating func remove(_ episode: Episode, id: Int?) {
        for code in Self.codes(episode.showNames, id, episode.season, episode.number) {
            years[code] = years[code]?.filter { !Self.isPossible($0, for: episode) }
        }
    }

    private static func isPossible(_ year: String, for episode: Episode) -> Bool {
        year.isEmpty || episode.showNames.compactMap(Release.year).allSatisfy { $0 == year }
    }

    private static func codes(_ shows: Set<String>, _ id: Int?, _ season: Int, _ number: Int) -> Set<String> {
        let names = shows.map(Release.key) + (id.map { ["tmdbid-\($0)"] } ?? [])
        return Set(names.map { History.code("\($0) \(season) \(number)") })
    }
}
