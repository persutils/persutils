import Foundation

enum Filing: String, Codable {
    case filed = "Filed"
    case inLibrary = "Already in Library"
    case noShowFolder = "No Show Folder"
    case failed = "Couldn’t File"
}

struct Library {
    let shows: URL
    var history = History()

    @concurrent func file(_ episodes: [Episode]) async -> (outcomes: [Episode: Filing], needsRetry: Bool) {
        let videos = Self.videos(in: shows, levels: 2)
        var outcomes: [Episode: Filing] = [:]
        var needsRetry = false
        for episode in episodes {
            let matches = videos.filter {
                $0.holds(episode) && episode.showKeys.contains(Release.key($0.release.show))
            }
            guard let video = matches.max(by: { $0.size < $1.size }) else { continue }
            if video.changed.timeIntervalSinceNow < -10 {
                outcomes[episode] = file(video, as: episode)
            } else {
                needsRetry = true
            }
        }
        return (outcomes, needsRetry)
    }

    private func file(_ video: Video, as episode: Episode) -> Filing {
        do {
            let matches = Self.matches(for: episode.showKeys, in: try Self.folders(in: shows), history)
            guard matches.count == 1, let show = matches.first else { return .noShowFolder }
            let season = try Self.season(episode.season, in: show)
            guard !Self.videos(in: season, levels: 1).contains(where: { $0.holds(episode) }) else { return .inLibrary }
            try Self.move(video.url, to: season.appending(path: Self.name(video, in: show)))
            return .filed
        } catch {
            return .failed
        }
    }

    func addFolder(for show: Show) throws {
        let isPresent = try Self.folders(in: shows).contains { Self.holds($0, show.id) }
        guard !isPresent else { return }
        let folder = shows.appending(path: show.folderName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    }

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

    private static func videos(in folder: URL, levels: Int) -> [Video] {
        let found = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: Array(Video.properties), options: .skipsHiddenFiles)
        var videos: [Video] = []
        while let url = found?.nextObject() as? URL {
            if let video = Video(url) { videos.append(video) }
            if found?.level == levels { found?.skipDescendants() }
        }
        return videos
    }
}

struct Video {
    static let properties: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]

    let url: URL
    let release: Release
    let size: Int
    let changed: Date

    init?(_ url: URL) {
        let name = url.deletingPathExtension().lastPathComponent
        guard Self.isVideo(url),
              name.firstMatch(of: /(?i)\bsample\b/) == nil,
              let release = Release(name) ?? Release(url.deletingLastPathComponent().lastPathComponent),
              let values = try? url.resourceValues(forKeys: Self.properties), values.isRegularFile == true,
              let size = values.fileSize, let changed = values.contentModificationDate
        else { return nil }
        self.url = url
        self.release = release
        self.size = size
        self.changed = changed
    }

    static func isVideo(_ url: URL) -> Bool {
        ["mkv", "mp4", "m4v", "avi"].contains(url.pathExtension.lowercased())
    }

    func holds(_ episode: Episode) -> Bool {
        release.season == episode.season && release.numbers.contains(episode.number)
    }
}
