import Foundation
import Testing
@testable import Aired

private func episode(_ title: String, torrent: String = "") throws -> Episode {
    try #require(Episode([
        "title": title, "link": "magnet:?xt=urn:btih:example&dn=\(torrent)", "pubDate": "Tue, 01 Dec 2026 10:00:00 +0000",
    ]))
}

private func history(_ files: [(show: String, file: String)]) throws -> History {
    var seen = Seen()
    for (show, file) in files {
        let release = try #require(Release(file))
        seen.add(release.season, release.numbers, of: show)
    }
    var history = History()
    history.remember(seen)
    return history
}

@Test func remembersAnEpisodeUnderAnyRelease() throws {
    let history = try history([("Night Ferry", "Night Ferry S02E05-E06")])
    for title in ["Night Ferry 2x05", "night.ferry.S02E06.720p", "Night Ferry 2025 2x05"] {
        #expect(history.hasSeen(try episode(title)), "\(title)")
    }
    for title in ["Night Ferry 2x07", "Night Ferry 1x05", "Low Tide 2x05"] {
        #expect(!history.hasSeen(try episode(title)), "\(title)")
    }
}

@Test func remembersAcrossFolderNames() throws {
    let history = try history([("Night Ferry (2025) [tmdbid-1]", "Night Ferry S01E01")])
    #expect(history.hasSeen(try episode("Night Ferry 1x01")))
    #expect(history.hasSeen(try episode("Night Ferry 1x01", torrent: "Night.Ferry.2025.S01E01")))
    #expect(!history.hasSeen(try episode("Night Ferry 1x01", torrent: "Night.Ferry.1998.S01E01")))
}

@Test func remembersAShowSavedUnderAnotherName() throws {
    var history = try history([("The Harbour Boat (2026) [tmdbid-9]", "The Harbour Boat S01E01")])
    #expect(!history.hasSeen(try episode("Harbour Boat 1x01")))
    history.choose("The Harbour Boat (2026) [tmdbid-9]", for: "Harbour Boat")
    #expect(history.hasSeen(try episode("Harbour Boat 1x01")))
}

@Test func showsOneEpisodeAgain() throws {
    var history = try history([
        ("Night Ferry (2025)", "Night Ferry S01E01"), ("Night Ferry (1998)", "Night Ferry S01E01"),
        ("Night Ferry (2025)", "Night Ferry S01E02"),
    ])
    history.forget(try episode("Night Ferry 2025 1x01"))
    #expect(!history.hasSeen(try episode("Night Ferry 2025 1x01")))
    #expect(history.hasSeen(try episode("Night Ferry 1998 1x01")))
    #expect(history.hasSeen(try episode("Night Ferry 1x02")))
}

@Test func keepsWhatItRemembersWithoutNames() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let season = root.appending(path: "Night Ferry (2025)/Season 01")
    try FileManager.default.createDirectory(at: season, withIntermediateDirectories: true)
    try Data().write(to: season.appending(path: "S01E01.mkv"))
    try Data().write(to: root.appending(path: "Low.Tide.S01E02.mkv"))
    var history = History()
    history.remember(try await Owned.read(root).seen)
    try FileManager.default.removeItem(at: root.appending(path: "Night Ferry (2025)"))
    history.remember(try await Owned.read(root).seen)
    history.update(for: [try episode("Salt Road 1x01")])

    let settings = try #require(UserDefaults(suiteName: "AiredSeenTests"))
    defer { settings.removePersistentDomain(forName: "AiredSeenTests") }
    history.save(in: settings)
    let saved = History.saved(in: settings)
    #expect(saved.hasSeen(try episode("Night Ferry 1x01")))
    #expect(saved.hasSeen(try episode("Low Tide 1x02")))
    let text = String(decoding: try #require(settings.data(forKey: "history")), as: UTF8.self).lowercased()
    #expect(!text.contains("ferry") && !text.contains("tide"))
}
