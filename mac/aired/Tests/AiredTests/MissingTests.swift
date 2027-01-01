import Foundation
import Testing
@testable import Aired

private let show = "Night Ferry (2025) [tmdbid-1]"

private func owned(_ files: [String]) async throws -> Owned {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    for file in files.map({ root.appending(path: $0) }) {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: file)
    }
    return try await Owned.read(root)
}

private func season(_ season: Int, _ numbers: [String]) -> [String] {
    numbers.map { "\(show)/Season \(season)/Night Ferry S\(season)E\($0).mkv" }
}

private func episode(_ title: String) throws -> Episode {
    try #require(Episode([
        "title": title, "link": "magnet:?xt=urn:btih:example", "pubDate": "Tue, 01 Dec 2026 10:00:00 +0000",
    ]))
}

@Test func findsGapsBetweenOwnedEpisodes() async throws {
    let gaps = try await owned(
        season(1, ["03", "06", "08"]) + season(3, ["02-E03", "05"]) + season(0, ["01", "09"])
            + ["Low Tide (2021)/Season 01/Low Tide S01E01.mkv", "Low Tide (2021)/Season 01/Low Tide S01E03.mkv"]
    ).gaps(History())
    #expect(gaps.missing.map(\.title) == [
        "Low Tide S1 E2", "Night Ferry S1 E4–E5", "Night Ferry S1 E7", "Night Ferry S3 E4",
    ])
    #expect(gaps.count == 5)
    #expect(gaps.hidden.isEmpty)
}

@Test func countsUnfiledDownloadsAsOwned() async throws {
    let gaps = try await owned(season(1, ["01", "04"]) + [
        "Night.Ferry.S01E02.mkv", "Night.Ferry.1998.S01E03.mkv", "Salt.Road.S01E01.mkv", "Salt.Road.S01E05.mkv",
    ]).gaps(History())
    #expect(gaps.missing.map(\.title) == ["Night Ferry S1 E3"])
}

@Test func leavesOutEpisodesItRemembers() async throws {
    var history = History()
    history.remember(try await owned(season(1, ["01", "02", "03", "04", "05", "06"])).seen)
    let gaps = try await owned(season(1, ["01", "03", "06", "08"])).gaps(history)
    #expect(gaps.missing.map(\.title) == ["Night Ferry S1 E7"])
    #expect(gaps.hidden.map(\.title) == ["Night Ferry S1 E2", "Night Ferry S1 E4–E5"])
}

@Test func hidesAGapAndShowsItAgain() async throws {
    let owned = try await owned(season(1, ["01", "04", "06"]))
    var history = History()
    let gap = try #require(owned.gaps(history).missing.first)
    history.hide(gap)
    #expect(owned.gaps(history).missing.map(\.title) == ["Night Ferry S1 E5"])
    #expect(owned.gaps(history).hidden == [gap])
    #expect(history.hasSeen(try episode("Night Ferry 1x02")))
    #expect(!history.hasSeen(try episode("Night Ferry 1998 1x02")))
    let text = String(decoding: try JSONEncoder().encode(history), as: UTF8.self).lowercased()
    #expect(!text.contains("ferry"))
    history.showAgain(gap)
    #expect(owned.gaps(history).missing.count == 2)
    #expect(owned.gaps(history).hidden.isEmpty)
    #expect(!history.hasSeen(try episode("Night Ferry 1x02")))
}

@Test func listsEachEpisodeOnce() async throws {
    let owned = try await owned(season(1, ["01", "02"]))
    var others = Others()
    let link = try #require(URL(string: "feed:other"))
    others.update([link: .success([try episode("Night Ferry 1x03"), try episode("Salt Road 1x01"), try episode("Low Tide 1x01")])])
    var history = History()
    history.follow(try episode("Low Tide 1x01"))
    let main = [try episode("Night Ferry 1x02"), try episode("Night Ferry 1x03")]
    let lists = EpisodeLists(main: main, others: others, owned: owned, history: history)
    #expect(Set(lists.available.map(\.title)) == ["Night Ferry S1 E3", "Low Tide S1 E1"])
    #expect(lists.unfollowed.map(\.title) == ["Salt Road S1 E1"])
    #expect(lists.details(of: lists.unfollowed[0]).hasSuffix(" · New show"))
}
