import Foundation
import Testing
@testable import Aired

private let first = URL(filePath: "/first")
private let second = URL(filePath: "/second")

private func episode(_ title: String, day: String = "01") throws -> Episode {
    try #require(Episode([
        "title": title, "link": "magnet:?xt=urn:btih:example", "pubDate": "Tue, \(day) Dec 2026 10:00:00 +0000",
    ]))
}

private func others(_ answers: [URL: Others.Answer]) -> Others {
    var others = Others()
    others.update(answers)
    return others
}

@Test func listsEachEpisodeInTheQualityClosestTo1080p() throws {
    let copies = try ["Low Tide 1x01", "Low Tide 1x01 480p", "Low Tide 1x01 2160p", "Low Tide 1x01 720p", "Low Tide 1x01 1080p"]
        .map { try episode($0) }
    for count in 1...copies.count {
        let best = others([first: .success(Array(copies.prefix(count)))]).episodes
        let expected = [nil, "480p", "480p", "720p", "1080p"][count - 1]
        #expect(best.map(\.quality) == [expected])
    }
}

@Test func listsAnEpisodeInSeveralFeedsOnce() throws {
    let others = others([
        first: .success([try episode("Low.Tide.2024.S01E01.1080p"), try episode("Night Ferry 1x01", day: "08")]),
        second: .success([try episode("Low Tide 1x01 720p", day: "15"), try episode("Low Tide 1998 1x02", day: "15")]),
    ])
    #expect(others.episodes.map(\.title) == ["Low Tide 1998 S1 E2", "Night Ferry S1 E1", "Low Tide 2024 S1 E1"])
    #expect(others.unlisted(in: [try episode("Low Tide 1x01"), try episode("Low Tide 2024 1x02")]).map(\.title)
        == ["Low Tide 1998 S1 E2", "Night Ferry S1 E1"])
}

@Test func keepsTheLastEpisodesOfAFeedThatFails() throws {
    let (tide, ferry) = (try episode("Low Tide 1x01"), try episode("Night Ferry 1x01", day: "08"))
    var others = others([first: .success([tide]), second: .success([])])
    #expect(others.isComplete)
    others.update([first: .failure(.noAnswer), second: .success([ferry])])
    #expect(others.episodes == [ferry, tide])
    #expect(!others.isComplete)
    others.update([second: .success([ferry])])
    #expect(others.episodes == [ferry])
}

@Test func explainsFeedProblems() throws {
    let working = Others.Answer.success([try episode("Low Tide 1x01")])
    #expect(Others().isEmpty && others([:]).isEmpty)
    #expect(others([first: working]).problem == nil)
    #expect(others([first: .failure(.status(403))]).problem == "Feed isn’t responding")
    #expect(others([first: working, second: .failure(.noAnswer)]).problem == "1 of 2 feeds isn’t responding")
    #expect(others([first: .failure(.noAnswer), second: .failure(.status(500))]).problem == "2 of 2 feeds aren’t responding")
    #expect(others([first: working, second: .success([])]).problem == "1 of 2 feeds has no episodes Aired can open")
    #expect(others([first: .failure(.unknownFormat)]).problem == "Feed has no episodes Aired can open")
    var refused = Others()
    refused.fail(.linkRefused)
    #expect(!refused.isEmpty && !refused.isComplete)
}

@Test func countsTheEpisodesListed() throws {
    let others = others([first: .success([try episode("Low Tide 1x01")])])
    #expect(others.summary(listing: 20, of: 34) == "Newest 20 of 34 episodes")
    #expect(others.summary(listing: 1, of: 1) == "1 episode")
    #expect(others.summary(listing: 0, of: 0) == "No episodes to download")
}

@Test func readsSeveralSavedLinks() {
    #expect(Feed.links(in: "a://one  a://two a://one").count == 2)
    #expect(Feed.links(in: "").isEmpty)
}
