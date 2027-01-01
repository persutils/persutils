import Foundation
import Testing
@testable import Aired

private func episode(_ title: String) throws -> Episode {
    try #require(Episode([
        "title": title, "link": "magnet:?xt=urn:btih:example", "pubDate": "Tue, 01 Dec 2026 10:00:00 +0000",
    ]))
}

@Test func followsLaterEpisodesOfAShow() throws {
    var history = History()
    history.follow(try episode("Night Ferry 2x05 720p"))
    for title in ["night.ferry.S02E06.1080p", "Night Ferry 2025 3x01"] {
        #expect(history.isFollowing(try episode(title)), "\(title)")
    }
    #expect(!history.isFollowing(try episode("Night Ferry Extra 2x06")))
}

@Test func followsOnlyTheShowOfThatYear() throws {
    var history = History()
    history.follow(try episode("Night Ferry 2025 1x01"))
    #expect(history.isFollowing(try episode("Night Ferry 1x02")))
    #expect(!history.isFollowing(try episode("Night Ferry 1998 1x02")))
}

@Test func stopsFollowingOneShow() throws {
    var history = History()
    history.follow(try episode("Night Ferry 2025 1x01"))
    history.follow(try episode("Night Ferry 1998 1x01"))
    history.follow(try episode("Low Tide 1x01"))
    history.stopFollowing(try episode("Night Ferry 2025 1x02"))
    #expect(!history.isFollowing(try episode("Night Ferry 2025 1x03")))
    #expect(history.isFollowing(try episode("Night Ferry 1998 1x03")))
    #expect(history.isFollowing(try episode("Low Tide 1x03")))
}

@Test func listsEachFollowedShowOnce() throws {
    var history = History()
    history.follow(try episode("Low Tide 1x01"))
    var others = Others()
    others.update([URL(filePath: "/feed"): .success(try ["Low Tide 1x01", "low.tide.S01E02", "Salt Road 1x01"].map { try episode($0) })])
    #expect(others.followed(in: history).count == 1)
}

@Test func savesFollowedShowsWithoutNames() throws {
    let settings = try #require(UserDefaults(suiteName: "AiredFollowedTests"))
    defer { settings.removePersistentDomain(forName: "AiredFollowedTests") }
    var history = History()
    history.follow(try episode("Night Ferry 1x01"))
    history.update(for: [try episode("Salt Road 1x01")])
    history.save(in: settings)
    #expect(History.saved(in: settings).isFollowing(try episode("Night Ferry 1x02")))
    let text = String(decoding: try #require(settings.data(forKey: "history")), as: UTF8.self)
    #expect(!text.lowercased().contains("ferry"))
}
