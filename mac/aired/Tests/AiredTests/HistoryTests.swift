import Foundation
import Testing
@testable import Aired

private let firstCheck = Date(timeIntervalSince1970: 1_796_119_200)

private func episode(_ number: Int, day: String = "01") throws -> Episode {
    try #require(Episode([
        "title": "Night Ferry 2x\(number)", "link": "magnet:?xt=urn:btih:example",
        "pubDate": "Tue, \(day) Dec 2026 10:00:00 +0000",
    ]))
}

private func history(for episodes: [Episode]) -> History {
    var history = History()
    history.update(for: episodes, at: firstCheck)
    return history
}

@Test func treatsTheFirstFeedAsEarlier() throws {
    let first = try episode(1)
    #expect(!History().isNew(first))
    #expect(!history(for: [first]).isNew(first))
}

@Test func treatsLaterReleasesAsNewUntilOpened() throws {
    let first = try episode(1)
    let later = try episode(2, day: "08")
    var history = history(for: [first])
    history.update(for: [later, first])
    #expect(history.isNew(later))
    history.markOpened(later)
    #expect(!history.isNew(later))
    #expect(history.isOpened(try episode(2, day: "15")))
    #expect(!history.isOpened(first))
}

@Test func forgetsEpisodesThatLeaveTheFeed() throws {
    let first = try episode(1)
    var history = history(for: [first])
    history.markOpened(first)
    history.update(for: [])
    #expect(history.isOpened(first))
    history.update(for: [try episode(2)])
    #expect(!history.isOpened(first))
}

@Test func remembersOpenedEpisodesWhenAFeedFails() throws {
    let first = try episode(1)
    var history = history(for: [first])
    history.markOpened(first)
    history.update(for: [try episode(2)], isComplete: false)
    #expect(history.isOpened(first))
}

@Test func savesCodesInsteadOfNames() throws {
    let settings = try #require(UserDefaults(suiteName: "AiredTests"))
    defer { settings.removePersistentDomain(forName: "AiredTests") }
    let first = try episode(1)
    var history = history(for: [first])
    history.markOpened(first)
    history.save(in: settings)
    #expect(History.saved(in: settings) == history)
    let text = String(decoding: try #require(settings.data(forKey: "history")), as: UTF8.self)
    #expect(!text.lowercased().contains("ferry"))
}

@Test func readsHistorySavedByEarlierVersions() throws {
    let settings = try #require(UserDefaults(suiteName: "AiredEarlierTests"))
    defer { settings.removePersistentDomain(forName: "AiredEarlierTests") }
    settings.set(Data(#"{"opened":["a"],"firstChecked":0,"filings":{"a":"Filed"}}"#.utf8), forKey: "history")
    #expect(History.saved(in: settings) != History())
}
