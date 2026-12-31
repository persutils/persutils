import Foundation

struct Tidy: Equatable, Sendable {
    struct Move: Hashable, Sendable {
        let source: URL
        let destination: URL
    }

    enum Reason: String {
        case unclearName = "name is unclear"
        case noShowFolder = "no matching show folder"
        case changing = "file is still changing"
        case duplicate = "episode is already there"
    }

    struct Stay: Hashable, Sendable {
        let file: URL
        let reason: Reason
    }

    let root: URL
    private(set) var episodes: [Move] = []
    private(set) var staying: [Stay] = []

    @concurrent static func plan(for shows: URL, history: History = History()) async throws -> Tidy {
        let folders = try Library.folders(in: shows)
        let files = Library.files(in: shows)
        var tidy = Tidy(root: files.first?.deletingLastPathComponent() ?? shows)
        var videos = files.filter(isListed).map { ($0, nil as URL?) }
        for show in folders {
            let files = Library.files(in: show).filter(isListed)
            guard try Library.isShow(show) else {
                videos += files.sorted { Video($0)?.size ?? 0 > Video($1)?.size ?? 0 }.map { ($0, nil) }
                continue
            }
            videos += files.map { ($0, show) }
            for season in try Library.folders(in: show) {
                guard Library.number(of: season) ?? 0 > 0 else { continue }
                videos += Library.files(in: season)
                    .filter { Video($0) != nil }
                    .map { ($0, show) }
            }
        }
        for (file, show) in videos {
            guard let video = Video(file) else {
                tidy.staying.append(Stay(file: file, reason: .unclearName))
                continue
            }
            guard let target = destination(of: video, in: show, among: folders, history) else {
                tidy.staying.append(Stay(file: file, reason: .noShowFolder))
                continue
            }
            if target.path.localizedCaseInsensitiveCompare(file.path) == .orderedSame { continue }
            guard video.isFinished else {
                tidy.staying.append(Stay(file: file, reason: .changing))
                continue
            }
            if tidy.holds(video, at: target) {
                tidy.staying.append(Stay(file: file, reason: .duplicate))
            } else {
                tidy.episodes.append(Move(source: file, destination: target))
            }
        }
        return tidy
    }

    @concurrent func apply() async -> Int {
        episodes.count {
            Video($0.source)?.isFinished == true && (try? Library.move($0.source, to: $0.destination)) != nil
        }
    }

    @concurrent static func file(_ moves: [Move], in shows: URL, history: History = History()) async throws -> Int {
        let current = try await plan(for: shows, history: history).episodes
        return moves.count { current.contains($0) && (try? Library.move($0.source, to: $0.destination)) != nil }
    }

    private static func isListed(_ file: URL) -> Bool {
        Video.isVideo(file) && !Video.isSample(file)
    }

    private static func destination(of video: Video, in show: URL?, among folders: [URL], _ history: History) -> URL? {
        let name = video.release.show
        let matches = Library.matches(for: name, in: folders, history)
        guard matches.count < 2, let folder = matches.first ?? show, show == nil || show == folder,
              Library.isSameYear(name, folder.lastPathComponent),
              let season = try? Library.season(video.release.season, in: folder)
        else { return nil }
        return season.appending(path: Library.name(video, in: folder))
    }

    private func holds(_ video: Video, at target: URL) -> Bool {
        let folder = target.deletingLastPathComponent()
        let planned = episodes.map(\.destination).filter { $0.deletingLastPathComponent() == folder }
        let present = Library.files(in: folder).filter { Video.isVideo($0) && $0.path != video.url.path } + planned
        return present.compactMap { Release($0.deletingPathExtension().lastPathComponent) }.contains {
            $0.season == video.release.season && $0.numbers.overlaps(video.release.numbers)
        }
    }
}

extension Tidy {
    struct Row: Equatable {
        let before: String
        let after: String
        let isStaying: Bool
    }

    var rows: [Row] {
        staying.map { Row(before: name($0.file), after: "Stays in place: \($0.reason.rawValue)", isStaying: true) }
            + episodes.map { Row(before: name($0.source), after: name($0.destination), isStaying: false) }
    }

    var question: String {
        episodes.isEmpty ? "Nothing to Tidy" : "Tidy \(Self.count(episodes.count))?"
    }

    var details: String {
        let rest = staying.count == 1 ? "1 video will stay in place." : "\(staying.count) videos will stay in place."
        return [episodes.isEmpty ? nil : "You can’t undo this.", staying.isEmpty ? nil : rest]
            .compactMap { $0 }.joined(separator: " ")
    }

    static func count(_ episodes: Int) -> String {
        episodes == 1 ? "1 Video" : "\(episodes) Videos"
    }

    func path(_ file: URL) -> String {
        file.pathComponents.dropFirst(root.pathComponents.count - 1).joined(separator: " › ")
    }

    static func title(_ file: URL) -> String {
        guard let release = Release(file.deletingPathExtension().lastPathComponent) else { return file.lastPathComponent }
        let last = release.numbers.count > 1 ? "–\(release.numbers.upperBound)" : ""
        return "\(release.show) S\(release.season) E\(release.numbers.lowerBound)\(last)"
    }

    private func name(_ file: URL) -> String {
        file.pathComponents.dropFirst(root.pathComponents.count).joined(separator: " / ")
    }
}
