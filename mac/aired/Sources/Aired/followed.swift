import Foundation

struct Followed: Codable, Equatable {
    private var years: [String: Set<String>] = [:]

    func holds(_ episode: Episode) -> Bool {
        codes(for: episode).contains { code in
            years[code]?.contains { Self.isPossible($0, for: episode) } == true
        }
    }

    mutating func add(_ episode: Episode) {
        let year = episode.showNames.compactMap(Release.year).first ?? ""
        for code in codes(for: episode) { years[code, default: []].insert(year) }
    }

    mutating func remove(_ episode: Episode) {
        for code in codes(for: episode) { years[code] = years[code]?.filter { !Self.isPossible($0, for: episode) } }
    }

    private func codes(for episode: Episode) -> Set<String> {
        Set(episode.showNames.map { History.code(Release.key($0)) })
    }

    private static func isPossible(_ year: String, for episode: Episode) -> Bool {
        year.isEmpty || episode.showNames.compactMap(Release.year).allSatisfy { $0 == year }
    }
}
