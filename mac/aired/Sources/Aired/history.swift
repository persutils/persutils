import CryptoKit
import Foundation

struct History: Codable, Equatable {
    private var firstChecked: Date?
    private var opened: Set<String> = []
    private var filings: [String: Filing]?
    private var showIDs: [String: Int]?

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

    func filing(for episode: Episode) -> Filing? {
        filings?[Self.code(episode)]
    }

    func isWaiting(_ episode: Episode) -> Bool {
        isOpened(episode) && ![.filed, .inLibrary].contains(filing(for: episode))
    }

    mutating func markOpened(_ episode: Episode) {
        opened.insert(Self.code(episode))
        filings?[Self.code(episode)] = nil
    }

    mutating func record(_ outcomes: [Episode: Filing]) {
        let coded = outcomes.map { (Self.code($0), $1) }
        filings = (filings ?? [:]).merging(coded) { $1 }
    }

    mutating func update(for episodes: [Episode], at date: Date = .now) {
        firstChecked = firstChecked ?? date
        guard !episodes.isEmpty else { return }
        opened.formIntersection(episodes.map(Self.code))
        filings = filings?.filter { opened.contains($0.key) }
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

    private static func code(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
