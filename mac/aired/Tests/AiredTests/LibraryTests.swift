import Foundation
import Testing
@testable import Aired

private struct Sample {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    var shows: URL { root.appending(path: "TV", directoryHint: .isDirectory) }

    init(shows folders: [String]) throws {
        for folder in folders.map({ "TV/\($0)" }) {
            try FileManager.default.createDirectory(at: root.appending(path: folder), withIntermediateDirectories: true)
        }
    }

    func add(_ path: String, _ text: String = "video", age: Double = 60) throws {
        let file = root.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-age)], ofItemAtPath: file.path)
    }

    func text(_ path: String) -> String? {
        try? String(contentsOf: root.appending(path: path), encoding: .utf8)
    }

    func file(_ episode: Episode) async -> (Filing?, needsRetry: Bool) {
        let result = await Library(shows: shows).file([episode])
        return (result.outcomes[episode], result.needsRetry)
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

private func episode(_ title: String, show: String? = nil) throws -> Episode {
    var fields = ["title": title, "link": "magnet:?xt=urn:btih:example", "pubDate": "Tue, 01 Dec 2026 10:00:00 +0000"]
    fields["tv:show_name"] = show
    return try #require(Episode(fields))
}

private let show = "Night Ferry (2025) [tmdbid-1]"

@Test func movesIntoTheExistingShowFolder() async throws {
    let sample = try Sample(shows: [show, "Night Ferry Extra (2025)"])
    defer { sample.remove() }
    try sample.add("TV/Night.Ferry.S02E05.1080p.WEB.mkv")
    try sample.add("TV/Night.Ferry.S02E05.1080p.WEB.en.srt", "subtitles")
    #expect(await sample.file(try episode("Night Ferry 2x05")) == (.filed, false))
    #expect(sample.text("TV/\(show)/Season 02/Night Ferry S02E05.mkv") == "video")
    #expect(sample.text("TV/\(show)/Season 02/Night Ferry S02E05.en.srt") == "subtitles")
    #expect(sample.text("TV/Night.Ferry.S02E05.1080p.WEB.mkv") == nil)
    #expect(await sample.file(try episode("Night Ferry 2x05")) == (nil, false))
}

@Test func neverReplacesAnEpisode() async throws {
    let sample = try Sample(shows: [show])
    defer { sample.remove() }
    try sample.add("TV/\(show)/Season 2/Night Ferry (2025) S02E04-E05 Harbour.mp4", "old")
    try sample.add("TV/Night.Ferry.S02E05.mkv")
    #expect(await sample.file(try episode("Night Ferry 2x05")) == (.inLibrary, false))
    #expect(sample.text("TV/\(show)/Season 2/Night Ferry (2025) S02E04-E05 Harbour.mp4") == "old")
    #expect(sample.text("TV/Night.Ferry.S02E05.mkv") == "video")
}

@Test func takesTheMainVideoFromAFolder() async throws {
    let sample = try Sample(shows: [show])
    defer { sample.remove() }
    try sample.add("TV/Night.Ferry.S02E05E06.1080p/a1b2.mkv", "whole episode")
    try sample.add("TV/Night.Ferry.S02E05E06.1080p/sample.mkv", "a much longer sample text")
    try sample.add("TV/Night.Ferry.S02E05E06.1080p/notes.txt")
    #expect(await sample.file(try episode("Night Ferry 2x05")) == (.filed, false))
    #expect(sample.text("TV/\(show)/Season 02/Night Ferry S02E05-E06.mkv") == "whole episode")
}

@Test func waitsForFinishedFiles() async throws {
    let sample = try Sample(shows: [show])
    defer { sample.remove() }
    try sample.add("TV/Night.Ferry.S02E05.mkv.part")
    try sample.add("TV/Night.Ferry.S02E06.mkv")
    try sample.add("TV/Other.Ferry.S02E05.mkv")
    #expect(await sample.file(try episode("Night Ferry 2x05")) == (nil, false))
    try sample.add("TV/Night.Ferry.S02E05.mkv", age: 0)
    #expect(await sample.file(try episode("Night Ferry 2x05")) == (nil, true))
}

@Test func reportsWhatItCannotFile() async throws {
    let sample = try Sample(shows: ["Low Tide (2019)", "Low Tide (2024)", show])
    defer { sample.remove() }
    try sample.add("TV/Low.Tide.S01E01.mkv")
    try sample.add("TV/Salt.Road.S01E01.mkv")
    #expect(await sample.file(try episode("Low Tide 1x01")).0 == .noShowFolder)
    #expect(await sample.file(try episode("Salt Road 1x01")).0 == .noShowFolder)
    #expect(sample.text("TV/Salt.Road.S01E01.mkv") == "video")
    try sample.add("TV/Night.Ferry.S02E05.mkv")
    try sample.add("TV/\(show)/Season 02")
    #expect(await sample.file(try episode("Night Ferry 2x05")).0 == .failed)
    #expect(sample.text("TV/Night.Ferry.S02E05.mkv") == "video")
}

@Test func matchesDifferentSpellingsOfAShow() {
    let names = ["Captain’s Log & Co", "captains.log.and.co", "Captain's Log & Co. (2024) [tmdbid-7]", "Captains Log and Co 2024"]
    #expect(Set(names.map(Release.key)).count == 1)
    #expect(Release.key("1923") == "1923")
    #expect(Release.key("Low Tide AU") != Release.key("Low Tide"))
}

@Test func filesANewShowUnderItsChosenName() async throws {
    let sample = try Sample(shows: [show])
    defer { sample.remove() }
    let episode = try episode("Harbour Boat 1x01")
    let chosen = Show(id: 9, name: "The Harbour Boat", originalName: "The Harbour Boat", year: "2026")
    try sample.add("TV/Harbour.Boat.S01E01.mkv")
    try sample.add("TV/Harbour.Boat.S01E02.mkv")
    var history = History()
    history.link(episode.showKeys, to: chosen)
    let library = Library(shows: sample.shows, history: history)
    #expect(await library.file([episode]).outcomes[episode] == .noShowFolder)
    try library.addFolder(for: chosen)
    try library.addFolder(for: chosen)
    #expect(await library.file([episode]).outcomes[episode] == .filed)
    #expect(sample.text("TV/The Harbour Boat (2026) [tmdbid-9]/Season 01/The Harbour Boat S01E01.mkv") == "video")
    #expect(try await Tidy.plan(for: sample.shows).episodes.isEmpty)
    #expect(try await Tidy.plan(for: sample.shows, history: history).episodes.count == 1)
}
