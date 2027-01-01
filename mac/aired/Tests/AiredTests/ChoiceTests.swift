import Foundation
import Testing
@testable import Aired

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

private func destinations(_ root: URL, _ history: History) async throws -> [String] {
    let tidy = try await Tidy.plan(for: root, history: history)
    return tidy.episodes.map { String(tidy.path($0.destination).drop { $0 != "›" }.dropFirst(2)) }
}

@Test func usesTheChosenFolder() async throws {
    let root = try library(["Low Tide (2019)", "Low Tide (2024)"], files: ["Low.Tide.S01E01.mkv", "Low.Tide.1998.S01E02.mkv"])
    defer { try? FileManager.default.removeItem(at: root) }
    var history = History()
    #expect(try await destinations(root, history) == [])
    history.choose("Low Tide (2024)", for: "Low Tide")
    #expect(try await destinations(root, history) == ["Low Tide (2024) › Season 01 › Low Tide S01E01.mkv"])
    history.choose("Low Tide (2019)", for: "Low Tide")
    history.choose("Low Tide (2024)", for: "Low Tide 1998")
    #expect(try await destinations(root, history).sorted() == [
        "Low Tide (2019) › Season 01 › Low Tide S01E01.mkv", "Low Tide (2024) › Season 01 › Low Tide S01E02.mkv",
    ])
}

@Test func movesAFileOutOfTheWrongShow() async throws {
    let root = try library(["Low Tide (2024)/Season 01"], files: ["Night Ferry/Season 01/Low Tide S01E01.mkv"])
    defer { try? FileManager.default.removeItem(at: root) }
    var history = History()
    #expect(try await destinations(root, history) == [])
    history.choose("Low Tide (2024)", for: "Low Tide")
    #expect(try await destinations(root, history) == ["Low Tide (2024) › Season 01 › Low Tide S01E01.mkv"])
}

@Test func createsAShowFolderOnce() async throws {
    let root = try library(["Low Tide (2024)", "Salt Road S01E01 1080p"], files: [])
    defer { try? FileManager.default.removeItem(at: root) }
    let show = Show(id: 9, name: "Salt Road", originalName: "Salt Road", year: "2026")
    #expect(try await Library.addFolder(for: show, in: root) == "Salt Road (2026) [tmdbid-9]")
    #expect(try await Library.addFolder(for: show, in: root) == "Salt Road (2026) [tmdbid-9]")
    #expect(try await Library.showFolders(in: root) == ["Low Tide (2024)", "Salt Road (2026) [tmdbid-9]"])
}

@Test func hidesEpisodesInAChosenFolder() async throws {
    let root = try library([], files: ["The Harbour Boat (2026)/Season 01/The Harbour Boat S01E01.mkv"])
    defer { try? FileManager.default.removeItem(at: root) }
    let episode = try #require(Episode([
        "title": "Harbour Boat 1998 1x01", "link": "magnet:?xt=urn:btih:example", "pubDate": "Tue, 01 Dec 2026 10:00:00 +0000",
    ]))
    let owned = try await Owned.read(root)
    var history = History()
    history.remember(owned.seen)
    #expect(!owned.holds(episode, history))
    #expect(!history.hasSeen(episode))
    history.choose("The Harbour Boat (2026)", for: "Harbour Boat 1998")
    #expect(owned.holds(episode, history))
    #expect(history.hasSeen(episode))
    history.forget(episode)
    #expect(!history.hasSeen(episode))
    let text = String(decoding: try JSONEncoder().encode(history), as: UTF8.self).lowercased()
    #expect(!text.contains("harbour"))
}

@Test @MainActor func showsTheExactNewFolder() async throws {
    let root = try library(["Low Tide (2024) [tmdbid-7]"], files: [])
    defer { try? FileManager.default.removeItem(at: root) }
    let picker = ShowPicker(show: "", file: "Salt.Road.S01E01.mkv", shows: root)
    await picker.load()
    picker.choice = .show(Show(id: 7, name: "Low Tide", originalName: "Low Tide", year: "2023"))
    #expect(picker.newFolder == nil)
    #expect(picker.chosenFolder == "Low Tide (2024) [tmdbid-7]")
    picker.choice = .show(Show(id: 9, name: "Salt Road", originalName: "Salt Road", year: nil))
    #expect(picker.newFolder == "Salt Road [tmdbid-9]")
    #expect(try await Library.showFolders(in: root).count == 1)
    #expect(await picker.folder() == "Salt Road [tmdbid-9]")
    #expect(try await Library.showFolders(in: root).count == 2)
}
