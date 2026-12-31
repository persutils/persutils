import Foundation

enum Library {
    static func matches(for keys: Set<String>, in folders: [URL], _ history: History) -> [URL] {
        if let id = history.showID(for: keys), let folder = folders.first(where: { holds($0, id) }) { return [folder] }
        return folders.filter { keys.contains(Release.key($0.lastPathComponent)) }
    }

    private static func holds(_ folder: URL, _ id: Int) -> Bool {
        folder.lastPathComponent.contains("[tmdbid-\(id)]")
    }

    static func move(_ video: URL, to target: URL) throws {
        let folder = target.deletingLastPathComponent()
        let companions = companions(of: video)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: video, to: target)
        for (companion, ending) in companions {
            let name = target.deletingPathExtension().lastPathComponent + ending
            try? FileManager.default.moveItem(at: companion, to: folder.appending(path: name))
        }
    }

    private static func companions(of video: URL) -> [(URL, ending: String)] {
        let name = video.deletingPathExtension().lastPathComponent
        return files(in: video.deletingLastPathComponent())
            .filter { !Video.isVideo($0) }
            .filter { $0.lastPathComponent.hasPrefix(name + ".") || $0.lastPathComponent.hasPrefix(name + "-thumb.") }
            .map { ($0, String($0.lastPathComponent.dropFirst(name.count))) }
    }

    static func number(of season: URL) -> Int? {
        season.lastPathComponent.wholeMatch(of: /[Ss]eason (\d+)/).flatMap { Int($0.1) }
    }

    static func season(_ number: Int, in show: URL) throws -> URL {
        try folders(in: show).first { Self.number(of: $0) == number }
            ?? show.appending(path: String(format: "Season %02d", number), directoryHint: .isDirectory)
    }

    static func name(_ video: Video, in show: URL) -> String {
        let title = show.lastPathComponent.replacing(/\s*(?:\(\d{4}\)|\[).*$/, with: "")
        let numbers = video.release.numbers
        let first = String(format: "S%02dE%02d", video.release.season, numbers.lowerBound)
        let last = numbers.count > 1 ? String(format: "-E%02d", numbers.upperBound) : ""
        return "\(title) \(first)\(last).\(video.url.pathExtension.lowercased())"
    }

    static func files(in folder: URL) -> [URL] {
        let found = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        return (found ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func folders(in folder: URL) throws -> [URL] {
        try FileManager.default
            .contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)
            .filter { try $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true }
    }
}

struct Video {
    let url: URL
    let release: Release

    init?(_ url: URL) {
        let name = url.deletingPathExtension().lastPathComponent
        guard Self.isVideo(url),
              name.firstMatch(of: /(?i)\bsample\b/) == nil,
              let release = Release(name) ?? Release(url.deletingLastPathComponent().lastPathComponent),
              (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
        else { return nil }
        self.url = url
        self.release = release
    }

    static func isVideo(_ url: URL) -> Bool {
        ["mkv", "mp4", "m4v", "avi"].contains(url.pathExtension.lowercased())
    }
}
