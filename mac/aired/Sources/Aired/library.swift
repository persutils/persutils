import Foundation

enum Filing: String, Codable {
    case filed = "Filed"
    case inLibrary = "Already in Library"
    case noShowFolder = "No Show Folder"
    case failed = "Couldn’t File"
}

struct Library {
    let shows: URL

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
            let matches = try Self.folders(in: shows).filter {
                episode.showKeys.contains(Release.key($0.lastPathComponent))
            }
            guard matches.count == 1, let show = matches.first else { return .noShowFolder }
            let season = try Self.folders(in: show).first {
                $0.lastPathComponent.wholeMatch(of: /[Ss]eason (\d+)/).flatMap { Int($0.1) } == episode.season
            } ?? show.appending(path: String(format: "Season %02d", episode.season), directoryHint: .isDirectory)
            guard !Self.videos(in: season, levels: 1).contains(where: { $0.holds(episode) }) else { return .inLibrary }
            try Self.move(video.url, to: season.appending(path: Self.name(video, in: show)))
            return .filed
        } catch {
            return .failed
        }
    }

    static func move(_ video: URL, to target: URL) throws {
        let folder = target.deletingLastPathComponent()
        let subtitles = subtitles(of: video)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: video, to: target)
        for (subtitle, ending) in subtitles {
            let name = target.deletingPathExtension().lastPathComponent + ending
            try? FileManager.default.moveItem(at: subtitle, to: folder.appending(path: name))
        }
    }

    private static func subtitles(of video: URL) -> [(URL, ending: String)] {
        let name = video.deletingPathExtension().lastPathComponent
        return files(in: video.deletingLastPathComponent())
            .filter { ["srt", "ass", "ssa", "sub", "idx", "sup", "vtt"].contains($0.pathExtension.lowercased()) }
            .filter { $0.lastPathComponent.hasPrefix(name + ".") }
            .map { ($0, String($0.lastPathComponent.dropFirst(name.count))) }
    }

    private static func name(_ video: Video, in show: URL) -> String {
        let title = show.lastPathComponent.replacing(/\s*(?:\(\d{4}\)|\[).*$/, with: "")
        let numbers = video.release.numbers
        let first = String(format: "S%02dE%02d", video.release.season, numbers.lowerBound)
        let last = numbers.count > 1 ? String(format: "-E%02d", numbers.upperBound) : ""
        return "\(title) \(first)\(last).\(video.url.pathExtension.lowercased())"
    }

    private static func files(in folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
    }

    private static func folders(in folder: URL) throws -> [URL] {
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

private struct Video {
    static let properties: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]

    let url: URL
    let release: Release
    let size: Int
    let changed: Date

    init?(_ url: URL) {
        let name = url.deletingPathExtension().lastPathComponent
        guard ["mkv", "mp4", "m4v", "avi"].contains(url.pathExtension.lowercased()),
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

    func holds(_ episode: Episode) -> Bool {
        release.season == episode.season && release.numbers.contains(episode.number)
    }
}
