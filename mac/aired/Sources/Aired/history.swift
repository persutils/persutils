import CryptoKit
import Foundation

struct History: Codable, Equatable {
    private var firstChecked: Date?
    private var opened: Set<String> = []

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
        if !episodes.isEmpty { opened.formIntersection(episodes.map(Self.code)) }
    }

    private static func code(_ episode: Episode) -> String {
        SHA256.hash(data: Data(episode.title.lowercased().utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
