import Foundation
import Testing
@testable import Aired

private let show = "Night Ferry (2025) [tmdbid-1]"

private func episode(_ title: String, torrent: String = "") throws -> Episode {
    try #require(Episode([
        "title": title, "link": "magnet:?xt=urn:btih:example&dn=\(torrent)", "pubDate": "Tue, 01 Dec 2026 10:00:00 +0000",
    ]))
}

private func owned(_ files: [String], beside folders: [String] = []) async throws -> Owned {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let link = root.appending(path: "link")
    try FileManager.default.createDirectory(at: root.appending(path: "a/b/TV"), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root.appending(path: "a/b"))
    let shows = link.appending(path: "TV")
    for folder in folders {
        try FileManager.default.createDirectory(at: shows.appending(path: folder), withIntermediateDirectories: true)
    }
    for file in files.map({ shows.appending(path: $0) }) {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: file)
    }
    return try await Owned.read(shows)
}

@Test func findsEpisodesInTheirShowFolder() async throws {
    let owned = try await owned([
        "\(show)/Season 02/Night Ferry S02E05-E06.mkv", "\(show)/Season 1/S01E02.mkv", "\(show)/Night Ferry 1x03.mkv",
        "\(show)/Extras/Night Ferry S01E09.mkv", "\(show)/Season 02/Night Ferry S02E08.srt",
    ])
    for title in ["Night Ferry 2x05", "night.ferry.S02E06", "Night Ferry 1x02", "Night Ferry 1x03"] {
        #expect(owned.holds(try episode(title), History()), "\(title)")
    }
    for title in ["Night Ferry 2x07", "Night Ferry 1x09", "Night Ferry 2x08", "Night Ferry Extra 2x05"] {
        #expect(!owned.holds(try episode(title), History()), "\(title)")
    }
}

@Test func findsDownloadsThatAreNotFiled() async throws {
    let owned = try await owned(["Low.Tide.S01E01.mkv", "Low Tide S01E02 1080p/a1.mkv", "Low.Tide.S01E03.mkv.part"])
    #expect(owned.holds(try episode("Low Tide 1x01"), History()))
    #expect(owned.holds(try episode("Low Tide 1x02"), History()))
    #expect(!owned.holds(try episode("Low Tide 1x03"), History()))
}

@Test func keepsSameNamedShowsApart() async throws {
    let one = try await owned(["\(show)/Season 01/Night Ferry S01E01.mkv", "Low.Tide.2019.S01E01.mkv"])
    #expect(!one.holds(try episode("Night Ferry 1998 1x01"), History()))
    #expect(!one.holds(try episode("Night Ferry 1x01", torrent: "Night.Ferry.1998.S01E01"), History()))
    #expect(one.holds(try episode("Night Ferry 1x01", torrent: "Night.Ferry.2025.S01E01"), History()))
    #expect(!one.holds(try episode("Low Tide 2024 1x01"), History()))
    let two = try await owned(["Low Tide (2019)/Season 01/Low Tide S01E01.mkv"], beside: ["Low Tide (2024)/Season 01"])
    #expect(!two.holds(try episode("Low Tide 1x01"), History()))
    #expect(two.holds(try episode("Low Tide 2019 1x01"), History()))
}

@Test func recognizesNewShows() async throws {
    let owned = try await owned([], beside: [show])
    #expect(!owned.isNewShow(try episode("Night Ferry 1x01"), History()))
    #expect(owned.isNewShow(try episode("Salt Road 1x01"), History()))
}

@Test func reportsAFolderItCannotRead() async {
    await #expect(throws: (any Error).self) {
        try await Owned.read(FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    }
}
