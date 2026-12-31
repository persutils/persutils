import Foundation
import Testing
@testable import Aired

private let show = "Night Ferry (2025) [tmdbid-1]"

private func tidied(_ files: [String]) async throws -> (files: [String], moved: Int, staying: Int) {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root.appending(path: show), withIntermediateDirectories: true)
    for file in files {
        let url = root.appending(path: file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(file.utf8).write(to: url)
    }
    let tidy = try await Tidy.plan(for: root)
    let moved = await tidy.apply()
    let left = try FileManager.default.subpathsOfDirectory(atPath: root.path).filter { $0.contains(".") && !$0.hasSuffix("]") }
    return (left.filter { !URL(filePath: $0).pathExtension.isEmpty && !$0.hasSuffix(show) }.sorted(), moved, tidy.staying.count)
}

@Test func movesLooseEpisodesWithTheirSubtitles() async throws {
    let result = try await tidied(["Night.Ferry.S02E05.1080p.mkv", "Night.Ferry.S02E05.1080p.en.srt", "notes.txt"])
    #expect(result.moved == 1)
    #expect(result.files == [
        "\(show)/Season 02/Night Ferry S02E05.en.srt", "\(show)/Season 02/Night Ferry S02E05.mkv", "notes.txt",
    ])
}

@Test func movesEpisodesFromTheWrongPlaceInAShow() async throws {
    let result = try await tidied(["\(show)/NF 2x01.mkv", "\(show)/Season 1/Night Ferry S02E02.mkv"])
    #expect(result.moved == 2)
    #expect(result.files == ["\(show)/Season 02/Night Ferry S02E01.mkv", "\(show)/Season 02/Night Ferry S02E02.mkv"])
}

@Test func renamesEpisodesInTheRightFolder() async throws {
    let old = "\(show)/Season 02/night.ferry.2x01.WEB", new = "\(show)/Season 02/Night Ferry S02E01"
    let result = try await tidied([old + ".mkv", old + ".nfo", old + "-thumb.jpg"])
    #expect(result.moved == 1)
    #expect(result.files == [new + "-thumb.jpg", new + ".mkv", new + ".nfo"])
}

@Test func leavesTidyEpisodesAndExtrasAlone() async throws {
    let files = [
        "\(show)/Season 00/Night Ferry S01E09.mkv", "\(show)/Season 02/Extras.mkv",
        "\(show)/Season 02/Night Ferry S02E01.mkv", "\(show)/Season 02/night ferry s02e02.mkv",
    ]
    let result = try await tidied(files)
    #expect(result == (files, 0, 0))
}

@Test func keepsTwoVersionsOfAnEpisode() async throws {
    let files = ["\(show)/Season 02/Night Ferry S02E03 1080p.mkv", "\(show)/Season 02/Night Ferry S02E03 720p.mkv"]
    let result = try await tidied(files)
    #expect(result == (files, 0, 2))
}

@Test func keepsVideosItCannotPlace() async throws {
    let files = [
        "\(show)/Season 02/Night Ferry S02E04-E05.mkv", "\(show)/Season 02/Night Ferry S02E06.mkv",
        "Holiday.mkv", "Night Ferry S02E06.mkv", "Night.Ferry.S02E05.mkv", "Night.Ferry.S02E06.mp4", "Salt.Road.S01E01.mkv",
    ].sorted()
    let result = try await tidied(files)
    #expect(result == (files, 0, 5))
}

@Test func movesOnlyOneOfTwoCopies() async throws {
    let result = try await tidied(["Night.Ferry.S02E05.720p.mkv", "Night.Ferry.S02E05.WEB.mp4"])
    #expect(result.files == ["\(show)/Season 02/Night Ferry S02E05.mkv", "Night.Ferry.S02E05.WEB.mp4"].sorted())
    #expect(result.staying == 1)
}

@Test func showsNamesBeforeAndAfter() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let season = root.appending(path: "\(show)/Season 02")
    try FileManager.default.createDirectory(at: season, withIntermediateDirectories: true)
    for file in ["Holiday.mkv", "Night.Ferry.S02E05.mkv", "Night.Ferry.S02E06.mkv", "Salt.Road.S01E01.mkv"] {
        try Data().write(to: root.appending(path: file))
    }
    try Data().write(to: season.appending(path: "ferry 2x06.mkv"))
    let tidy = try await Tidy.plan(for: root)
    #expect(tidy.question == "Tidy 2 Videos?")
    #expect(tidy.details == "You can’t undo this. 3 videos will stay in place.")
    #expect(tidy.rows == [
        Tidy.Row(before: "Holiday.mkv", after: "Stays in place: name is unclear", isStaying: true),
        Tidy.Row(before: "Night.Ferry.S02E06.mkv", after: "Stays in place: episode is already there", isStaying: true),
        Tidy.Row(before: "Salt.Road.S01E01.mkv", after: "Stays in place: no matching show folder", isStaying: true),
        Tidy.Row(before: "Night.Ferry.S02E05.mkv", after: "Season 02 / Night Ferry S02E05.mkv", isStaying: false),
        Tidy.Row(before: "Season 02 / ferry 2x06.mkv", after: "Season 02 / Night Ferry S02E06.mkv", isStaying: false),
    ])
}

@Test func usesTheShowSavedForAName() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let chosen = Show(id: 9, name: "The Harbour Boat", originalName: "The Harbour Boat", year: "2026")
    try FileManager.default.createDirectory(at: root.appending(path: chosen.folderName), withIntermediateDirectories: true)
    try Data().write(to: root.appending(path: "Harbour.Boat.S01E01.mkv"))
    var history = History()
    history.link([Release.key("Harbour Boat")], to: chosen)
    #expect(try await Tidy.plan(for: root).episodes.isEmpty)
    #expect(try await Tidy.plan(for: root, history: history).episodes.count == 1)
}
