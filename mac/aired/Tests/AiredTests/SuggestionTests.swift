import Foundation
import Testing
@testable import Aired

private let road = Show(id: 9, name: "Salt Road", originalName: "Saltvägen", year: "2026")
private let folder = "Salt Road (2026) [tmdbid-9]"

private func library(_ folders: [String], files: [String]) throws -> URL {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    for folder in folders {
        try FileManager.default.createDirectory(at: root.appending(path: folder), withIntermediateDirectories: true)
    }
    for file in files.map({ root.appending(path: $0) }) {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-60)], ofItemAtPath: file.path)
    }
    return root
}

private func names(_ root: URL) throws -> [String] {
    try Library.folders(in: root).map(\.lastPathComponent).sorted()
}

@Test func createsASuggestedFolderOnlyWhenFiling() async throws {
    let root = try library([], files: ["Salt.Road.S01E01.mkv", "Salt Road S01E02 1080p/Salt.Road.S01E02.mkv", "Salt.Road.S02E01.mkv"])
    defer { try? FileManager.default.removeItem(at: root) }
    let waiting = try await Tidy.plan(for: root)
    #expect(waiting.episodes.isEmpty)
    #expect(waiting.newShows == ["Salt Road"])
    let suggestions = ["saltroad": road]
    let tidy = try await Tidy.plan(for: root, suggestions: suggestions)
    #expect(tidy.newShows.isEmpty)
    #expect(tidy.staying.isEmpty)
    #expect(tidy.episodes.map(\.newFolder) == [folder, folder, folder])
    #expect(tidy.episodes.map(\.show) == [road, road, road])
    #expect(tidy.path(tidy.episodes[0].destination).hasSuffix(" › \(folder) › Season 01 › Salt Road S01E01.mkv"))
    #expect(try names(root) == ["Salt Road S01E02 1080p"])
    #expect(await Tidy.file(tidy.episodes, in: root, suggestions: suggestions) == 3)
    #expect(try names(root).contains(folder))
    #expect(FileManager.default.fileExists(atPath: root.appending(path: "\(folder)/Season 01/Salt Road S01E02.mkv").path))
}

@Test func filesEveryEpisodeUnderATranslatedName() async throws {
    let root = try library([], files: ["Saltvagen.S01E01.mkv", "Saltvagen.S01E02.mkv"])
    defer { try? FileManager.default.removeItem(at: root) }
    let suggestions = ["saltvagen": road]
    let moves = try await Tidy.plan(for: root, suggestions: suggestions).episodes
    #expect(await Tidy.file(moves, in: root, suggestions: suggestions) == 2)
    #expect(try names(root) == [folder])
    var history = History()
    #expect(history.choice(for: "Saltvagen") == nil)
    history.choose(filed: moves)
    #expect(history.choice(for: "Saltvagen") == "tmdbid-9")
}

@Test func suggestsAFolderThatIsAlreadyThere() async throws {
    for present in ["Saltvagen old name [tmdbid-9]", "Salt Road (2026)"] {
        let root = try library([present], files: ["Saltvagen.S01E01.mkv"])
        defer { try? FileManager.default.removeItem(at: root) }
        let move = try #require(try await Tidy.plan(for: root, suggestions: ["saltvagen": road]).episodes.first)
        #expect(move.newFolder == nil)
        #expect(move.destination.pathComponents.contains(present))
    }
}

@Test func suggestsNothingWhenFoldersCompete() async throws {
    let root = try library(["Low Tide (2019)", "Low Tide (2024)", "Night Ferry (2019)/Season 01"], files: [
        "Low.Tide.S01E01.mkv", "Night Ferry (2019)/Season 01/Night.Ferry.2024.S01E01.mkv",
    ])
    defer { try? FileManager.default.removeItem(at: root) }
    let tidy = try await Tidy.plan(for: root, suggestions: ["lowtide": road, "nightferry 2024": road])
    #expect(tidy.episodes.isEmpty)
    #expect(tidy.newShows.isEmpty)
    #expect(tidy.staying.map(\.reason) == [.noShowFolder, .noShowFolder])
}

@Test func prefersTheChosenShowToASuggestion() async throws {
    let root = try library(["Low Tide (2024)"], files: ["Salt.Road.S01E01.mkv"])
    defer { try? FileManager.default.removeItem(at: root) }
    var history = History()
    history.choose("Low Tide (2024)", for: "Salt Road")
    let move = try #require(try await Tidy.plan(for: root, history: history, suggestions: ["saltroad": road]).episodes.first)
    #expect(move.show == nil)
    #expect(move.destination.pathComponents.contains("Low Tide (2024)"))
}
