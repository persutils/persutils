import CryptoKit
import Foundation

struct History: Codable, Equatable {
    private var firstChecked: Date?
    private var opened: Set<String> = []
    private var showIDs: [String: Int]?
    private var choices: [String: String]?
    private var seen: Seen?
    private var followed: Followed?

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

    mutating func update(for episodes: [Episode], isComplete: Bool = true, at date: Date = .now) {
        firstChecked = firstChecked ?? date
        guard isComplete, !episodes.isEmpty else { return }
        opened.formIntersection(episodes.map(Self.code))
    }

    func isFollowing(_ episode: Episode) -> Bool {
        followed?.holds(episode) == true
    }

    mutating func follow(_ episode: Episode) {
        var all = followed ?? Followed()
        all.add(episode)
        followed = all
    }

    mutating func stopFollowing(_ episode: Episode) {
        followed?.remove(episode)
    }

    func hasSeen(_ episode: Episode) -> Bool {
        seen?.holds(episode, in: folders(for: episode)) == true
    }

    mutating func remember(_ owned: Seen) {
        var all = seen ?? Seen()
        all.add(owned)
        seen = all
    }

    mutating func forget(_ episode: Episode) {
        let folders = folders(for: episode)
        seen?.remove(episode.season, episode.number, of: episode.showNames, in: folders)
    }

    func hasSeen(_ season: Int, _ number: Int, of folder: String) -> Bool {
        seen?.holds(season, number, of: [folder], in: [Self.folderCode(folder)]) == true
    }

    mutating func hide(_ gap: Gap) {
        var all = seen ?? Seen()
        all.add(gap.season, gap.numbers, of: gap.folder)
        seen = all
    }

    mutating func showAgain(_ gap: Gap) {
        for number in gap.numbers { seen?.remove(gap.season, number, of: [gap.folder], in: [Self.folderCode(gap.folder)]) }
    }

    mutating func choose(_ folderName: String, for show: String) {
        choices = (choices ?? [:]).merging([Self.code(Release.fullKey(show)): Self.folderCode(folderName)]) { $1 }
    }

    mutating func choose(filed moves: [Tidy.Move]) {
        for move in moves where FileManager.default.fileExists(atPath: move.destination.path) {
            guard move.show != nil, let name = Release(video: move.source)?.show else { continue }
            let folder = move.destination.deletingLastPathComponent().deletingLastPathComponent()
            choose(folder.lastPathComponent, for: name)
        }
    }

    func choice(for show: String) -> String? {
        choices?[Self.code(Release.fullKey(show))]
    }

    func earlierChoice(for show: String) -> String? {
        showIDs?[Self.code(Release.key(show))].map { "tmdbid-\($0)" }
    }

    private func folders(for episode: Episode) -> [String] {
        episode.showNames.flatMap { [choice(for: $0), earlierChoice(for: $0)] }.compactMap { $0 }
    }

    static func folderCode(_ name: String) -> String {
        name.firstMatch(of: /\[(tmdbid-\d+)\]/).map { String($0.1) } ?? code(name)
    }

    private static func code(_ episode: Episode) -> String {
        code(episode.title.lowercased())
    }

    static func code(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
