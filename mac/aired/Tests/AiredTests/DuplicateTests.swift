import Foundation
import Testing
@testable import Aired

private let season = "Night Ferry (2025) [tmdbid-1]/Season 02"
private let filed = "\(season)/Night Ferry S02E05.mkv"
private let new = "Night.Ferry.S02E05.720p.mkv"

private struct Sample {
    let base = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    var root: URL { base.appending(path: "TV") }
    var bin: URL { base.appending(path: "Bin") }

    init(_ files: [String]) throws {
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        for file in files { try write(file, file) }
    }

    func write(_ path: String, _ text: String) throws {
        let file = root.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-60)], ofItemAtPath: file.path)
    }

    func text(_ path: String) -> String? { try? String(contentsOf: root.appending(path: path), encoding: .utf8) }

    var binned: [String] { Library.files(in: bin).map(\.lastPathComponent) }

    func duplicates() async throws -> [Tidy.Duplicate] {
        try await Tidy.plan(for: root).staying.compactMap(\.duplicate)
    }

    func keep(_ copy: Tidy.Copy, of duplicate: Tidy.Duplicate) async -> Tidy.Outcome {
        await Tidy.keep(copy, of: duplicate, in: root) { [bin] file in
            let place = bin.appending(path: file.lastPathComponent)
            try FileManager.default.moveItem(at: file, to: place)
            return place
        }
    }

    func remove() { try? FileManager.default.removeItem(at: base) }
}

@Test func keepsTheCurrentFile() async throws {
    let sample = try Sample([filed, new, "Night.Ferry.S02E05.720p.srt"])
    defer { sample.remove() }
    let duplicate = try #require(try await sample.duplicates().first)
    #expect(await sample.keep(duplicate.others[0], of: duplicate) == .kept)
    #expect(sample.text(filed) == filed)
    #expect(sample.binned == [new, "Night.Ferry.S02E05.720p.srt"])
    #expect(try await sample.duplicates().isEmpty)
}

@Test func replacesTheCurrentFile() async throws {
    let sample = try Sample([filed, "\(season)/Night Ferry S02E05.srt", new])
    defer { sample.remove() }
    let duplicate = try #require(try await sample.duplicates().first)
    #expect(await sample.keep(duplicate.file, of: duplicate) == .replaced)
    #expect(sample.text(filed) == new)
    #expect(sample.text(new) == nil)
    #expect(sample.binned == ["Night Ferry S02E05.mkv", "Night Ferry S02E05.srt"])
}

@Test func choosesBetweenTwoDownloads() async throws {
    let sample = try Sample(["\(season)/Night Ferry S02E01.mkv", new, "Night.Ferry.S02E05.WEB.mkv"])
    defer { sample.remove() }
    let duplicate = try #require(try await sample.duplicates().first)
    #expect(await sample.keep(duplicate.file, of: duplicate) == .replaced)
    #expect(sample.text(filed) == duplicate.file.file.lastPathComponent)
    #expect(sample.binned == [duplicate.others[0].file.lastPathComponent])
}

@Test func leavesChangedFilesAlone() async throws {
    let sample = try Sample([filed, new])
    defer { sample.remove() }
    let duplicate = try #require(try await sample.duplicates().first)
    try sample.write(filed, "a different size")
    #expect(await sample.keep(duplicate.file, of: duplicate) == .changed)
    #expect(await sample.keep(duplicate.others[0], of: duplicate) == .changed)
    #expect(sample.binned.isEmpty)
}

@Test func movesNothingWithoutATrash() async throws {
    let sample = try Sample([filed, new])
    defer { sample.remove() }
    let duplicate = try #require(try await sample.duplicates().first)
    let outcome = await Tidy.keep(duplicate.file, of: duplicate, in: sample.root) { _ in throw CocoaError(.fileWriteNoPermission) }
    guard case .noTrash = outcome else { return #expect(Bool(false), "\(outcome)") }
    #expect(sample.text(filed) == filed)
    #expect(sample.text(new) == new)
}

@Test func putsTheFileBackWhenFilingFails() async throws {
    let sample = try Sample([filed, new])
    defer { sample.remove() }
    let duplicate = try #require(try await sample.duplicates().first)
    let outcome = await Tidy.keep(duplicate.file, of: duplicate, in: sample.root) { [bin = sample.bin, root = sample.root] file in
        let place = bin.appending(path: file.lastPathComponent)
        try FileManager.default.moveItem(at: file, to: place)
        try FileManager.default.removeItem(at: root.appending(path: new))
        return place
    }
    #expect(outcome == .putBack)
    #expect(sample.text(filed) == filed)
}

@Test func neverTrashesAnotherEpisode() async throws {
    let both = "\(season)/Night Ferry S02E05-E06.mkv"
    let sample = try Sample([both, new])
    defer { sample.remove() }
    let duplicate = try #require(try await sample.duplicates().first)
    #expect(duplicate.rival(of: duplicate.file) == nil)
    #expect(await sample.keep(duplicate.file, of: duplicate) == .changed)
    #expect(duplicate.rival(of: duplicate.others[0]) == duplicate.file)
    #expect(sample.text(both) == both)
}
