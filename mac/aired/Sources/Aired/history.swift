import CryptoKit
import Foundation

struct History: Codable, Equatable {
    private var firstChecked: Date?
    private var opened: Set<String> = []
    private var showIDs: [String: Int]?
    private var seen: Seen?

    static func saved(in settings: UserDefaults = .standard) -> History {
        settings.data(forKey: "history").flatMap { try? JSONDecoder().decode(History.self, from: $0) } ?? History()
    }

    func save(in settings: UserDefaults = .standard) {
        settings.set(try? JSONEncoder().encode(self), forKey: "history")
    }

    func isOpened(_ episode: Episode) -> Bool {
        opened.contains(Self.code(episode))
    }

    func isNew(_ episode: Episode) -> Bool {
        guard let firstChecked else { return false }
        return episode.released > firstChecked && !isOpened(episode)
    }

    mutating func markOpened(_ episode: Episode) {
        opened.insert(Self.code(episode))
    }

    mutating func update(for episodes: [Episode], at date: Date = .now) {
        firstChecked = firstChecked ?? date
        guard !episodes.isEmpty else { return }
        opened.formIntersection(episodes.map(Self.code))
    }

    func hasSeen(_ episode: Episode) -> Bool {
        seen?.holds(episode, id: showID(of: episode)) == true
    }

    mutating func remember(_ owned: Seen) {
        var all = seen ?? Seen()
        all.add(owned)
        seen = all
    }

    mutating func forget(_ episode: Episode) {
        let id = showID(of: episode)
        seen?.remove(episode, id: id)
    }

    private func showID(of episode: Episode) -> Int? {
        showID(for: Set(episode.showNames.map(Release.key)))
    }

    func showID(for keys: Set<String>) -> Int? {
        keys.lazy.compactMap { showIDs?[Self.code($0)] }.first
    }

    mutating func link(_ keys: Set<String>, to show: Show) {
        showIDs = (showIDs ?? [:]).merging(keys.map { (Self.code($0), show.id) }) { $1 }
    }

    private static func code(_ episode: Episode) -> String {
        code(episode.title.lowercased())
    }

    static func code(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
