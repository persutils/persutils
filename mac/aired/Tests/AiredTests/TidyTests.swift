import Foundation
import Testing
@testable import Aired

private let show = "Night Ferry (2025) [tmdbid-1]"

private func age(_ file: URL) throws {
    try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-60)], ofItemAtPath: file.path)
}

private func tidied(_ files: [String], beside others: [String] = []) async throws -> (files: [String], moved: Int, staying: Int) {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    for folder in [show] + others {
        try FileManager.default.createDirectory(at: root.appending(path: folder), withIntermediateDirectories: true)
    }
    for file in files {
        let url = root.appending(path: file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(file.utf8).write(to: url)
        try age(url)
    }
    let tidy = try await Tidy.plan(for: root)
    let moved = await Tidy.file(tidy.episodes, in: root)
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
    #expect(result == (files, 0, 1))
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
        try age(root.appending(path: file))
    }
    try Data().write(to: season.appending(path: "ferry 2x06.mkv"))
    try age(season.appending(path: "ferry 2x06.mkv"))
    let tidy = try await Tidy.plan(for: root)
    func names(_ paths: [String]) -> [String] { paths.map { "\(root.lastPathComponent) › \($0)" } }
    #expect(tidy.staying.map { tidy.path($0.file) } == names(["Holiday.mkv", "Night.Ferry.S02E06.mkv", "Salt.Road.S01E01.mkv"]))
    #expect(tidy.staying.map(\.reason) == [.unclearName, .duplicate, .noShowFolder])
    #expect(tidy.episodes.map { tidy.path($0.source) } == names(["Night.Ferry.S02E05.mkv", "\(show) › Season 02 › ferry 2x06.mkv"]))
    #expect(tidy.episodes.map { tidy.path($0.destination) } == names([
        "\(show) › Season 02 › Night Ferry S02E05.mkv", "\(show) › Season 02 › Night Ferry S02E06.mkv",
    ]))
}

@Test func usesTheShowSavedForAName() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let chosen = Show(id: 9, name: "The Harbour Boat", originalName: "The Harbour Boat", year: "2026")
    try FileManager.default.createDirectory(at: root.appending(path: chosen.folderName), withIntermediateDirectories: true)
    try Data().write(to: root.appending(path: "Harbour.Boat.S01E01.mkv"))
    try age(root.appending(path: "Harbour.Boat.S01E01.mkv"))
    var history = History()
    history.choose(chosen.folderName, for: "harbour.boat")
    #expect(try await Tidy.plan(for: root).episodes.isEmpty)
    #expect(try await Tidy.plan(for: root, history: history).episodes.count == 1)
}

@Test func keepsAShowFromAnotherYearApart() async throws {
    let files = ["\(show)/Season 01/Night.Ferry.1998.S01E02.mkv", "Night.Ferry.1998.S01E01.mkv"]
    #expect(try await tidied(files) == (files, 0, 2))
    let result = try await tidied(["Night.Ferry.1998.S01E01.mkv"], beside: ["Night Ferry (1998)"])
    #expect(result.files == ["Night Ferry (1998)/Season 01/Night Ferry S01E01.mkv"])
}

@Test func ignoresASavedShowFromAnotherYear() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root.appending(path: show), withIntermediateDirectories: true)
    try Data().write(to: root.appending(path: "Night.Ferry.1998.S01E01.mkv"))
    try age(root.appending(path: "Night.Ferry.1998.S01E01.mkv"))
    var history = History()
    history.choose(show, for: "Night Ferry")
    #expect(try await Tidy.plan(for: root, history: history).episodes.isEmpty)
    let earlier = #"{"opened":[],"showIDs":{"\#(History.code("nightferry"))":1}}"#
    history = try JSONDecoder().decode(History.self, from: Data(earlier.utf8))
    #expect(history.earlierChoice(for: "Night Ferry") == "tmdbid-1")
    #expect(try await Tidy.plan(for: root, history: history).episodes.isEmpty)
}

@Test func choosesNoneOfSeveralShowFolders() async throws {
    let result = try await tidied(["Low.Tide.S01E01.mkv"], beside: ["Low Tide (2019)", "Low Tide (2024)"])
    #expect(result == (["Low.Tide.S01E01.mkv"], 0, 1))
}

@Test func leavesFilesThatAreStillChanging() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root.appending(path: show), withIntermediateDirectories: true)
    let file = root.appending(path: "Night.Ferry.S02E05.mkv")
    try Data().write(to: file)
    #expect(try await Tidy.plan(for: root).staying.map(\.reason) == [.changing])
    try age(file)
    let tidy = try await Tidy.plan(for: root)
    try Data("more".utf8).write(to: file)
    #expect(tidy.episodes.count == 1)
    #expect(await Tidy.file(tidy.episodes, in: root) == 0)
}

@Test func leavesADownloadFolderWithoutItsShow() async throws {
    let files = ["Salt Road S01E01 1080p/Salt.Road.S01E01.1080p.mkv"]
    #expect(try await tidied(files) == (files, 0, 1))
}

@Test func takesTheMainVideoFromADownloadFolder() async throws {
    let folder = "Night Ferry S02E05E06 1080p"
    let result = try await tidied(["\(folder)/a1.mkv", "\(folder)/longer name.mkv", "\(folder)/sample.mkv"])
    #expect(result.files == ["\(show)/Season 02/Night Ferry S02E05-E06.mkv", "\(folder)/a1.mkv", "\(folder)/sample.mkv"])
    #expect(result.moved == 1)
}

@Test func showsNamesWhenTheFolderIsReachedThroughALink() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root.appending(path: "a/b/TV"), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: root.appending(path: "link"), withDestinationURL: root.appending(path: "a/b"))
    try Data().write(to: root.appending(path: "a/b/TV/Salt.Road.S01E01.mkv"))
    let tidy = try await Tidy.plan(for: root.appending(path: "link/TV"))
    #expect(tidy.staying.map { tidy.path($0.file) } == ["TV › Salt.Road.S01E01.mkv"])
}

@Test func filesOnlyWhatIsStillAsShown() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let season = root.appending(path: "\(show)/Season 02")
    try FileManager.default.createDirectory(at: season, withIntermediateDirectories: true)
    for name in ["Night.Ferry.S02E05.mkv", "Night.Ferry.S02E06.mkv", "Night.Ferry.S02E07.mkv"] {
        try Data(name.utf8).write(to: root.appending(path: name))
        try age(root.appending(path: name))
    }
    let moves = try await Tidy.plan(for: root).episodes
    #expect(moves.count == 3)
    try Data("mine".utf8).write(to: season.appending(path: "Night Ferry S02E05.mkv"))
    try Data("more".utf8).write(to: root.appending(path: "Night.Ferry.S02E06.mkv"))
    #expect(await Tidy.file(moves, in: root) == 1)
    #expect(try String(contentsOf: season.appending(path: "Night Ferry S02E05.mkv"), encoding: .utf8) == "mine")
    #expect(Library.files(in: root).filter(Video.isVideo).count == 2)
    #expect(Library.files(in: season).map(\.lastPathComponent) == ["Night Ferry S02E05.mkv", "Night Ferry S02E07.mkv"])
}

@Test func describesFilesForTheWindow() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/TV", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
    try FileManager.default.createDirectory(at: root.appending(path: show), withIntermediateDirectories: true)
    let file = root.appending(path: "Night.Ferry.S02E05E06.mkv")
    try Data().write(to: file)
    try Data().write(to: root.appending(path: "Night.Ferry.S02E05.sample.mkv"))
    try age(file)
    let tidy = try await Tidy.plan(for: root)
    let move = try #require(tidy.episodes.first)
    #expect(tidy.staying.isEmpty)
    #expect(tidy.path(move.source) == "TV › Night.Ferry.S02E05E06.mkv")
    #expect(tidy.path(move.destination) == "TV › \(show) › Season 02 › Night Ferry S02E05-E06.mkv")
    #expect(Tidy.title(move.destination) == "Night Ferry S2 E5–6")
    #expect(Tidy.title(root.appending(path: "Holiday.mkv")) == "Holiday.mkv")
}

@Test func saysHowManyFilesWereFiled() {
    #expect(Tidy.result(filing: 1, filed: 1) == nil)
    #expect(Tidy.result(filing: 1, filed: 0) == "The file wasn’t filed. It changed, or it couldn’t be moved.")
    #expect(Tidy.result(filing: 3, filed: 3) == "3 files were filed.")
    #expect(Tidy.result(filing: 3, filed: 1) == "1 file was filed. 2 weren’t. They changed, or they couldn’t be moved.")
    #expect(Tidy.result(filing: 3, filed: 2) == "2 files were filed. 1 wasn’t. It changed, or it couldn’t be moved.")
}
