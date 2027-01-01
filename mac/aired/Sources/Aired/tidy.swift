import Foundation

struct Tidy: Equatable, Sendable {
    struct Move: Hashable, Sendable {
        let source: URL
        let destination: URL
        var show: Show?
        var newFolder: String?

        func isSameMove(as other: Move) -> Bool {
            source.path == other.source.path && destination.path == other.destination.path
        }
    }

    enum Reason {
        case unclearName, noShowFolder, changing, duplicate
    }

    struct Stay: Hashable, Sendable {
        let file: URL
        let reason: Reason
        var duplicate: Duplicate?
    }

    let root: URL
    private(set) var episodes: [Move] = []
    private(set) var staying: [Stay] = []
    private(set) var newShows: Set<String> = []

    @concurrent static func plan(
        for shows: URL, history: History = History(), suggestions: Suggestions = [:]
    ) async throws -> Tidy {
        let folders = try Library.folders(in: shows)
        let files = Library.files(in: shows)
        var tidy = Tidy(root: (files.first ?? folders.first)?.deletingLastPathComponent() ?? shows)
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
            let name = video.release.show
            var move = destination(of: video, in: show, among: folders, history).map { Move(source: file, destination: $0) }
            if move == nil, show == nil, Library.matches(for: name, in: folders, history).isEmpty {
                if let found = suggestions[Release.fullKey(name)] {
                    move = suggestion(for: video, found, among: folders, in: tidy.root)
                } else {
                    tidy.newShows.insert(name)
                }
            }
            guard let move else {
                tidy.staying.append(Stay(file: file, reason: .noShowFolder))
                continue
            }
            let target = move.destination
            if target.path.localizedCaseInsensitiveCompare(file.path) == .orderedSame { continue }
            guard video.isFinished else {
                tidy.staying.append(Stay(file: file, reason: .changing))
                continue
            }
            let others = tidy.others(like: video, at: target)
            if !others.isEmpty {
                let duplicate = Duplicate(file: Copy(video), others: others.map(Copy.init), destination: target)
                guard !tidy.staying.contains(where: { $0.duplicate?.isSamePair(as: duplicate) == true }) else { continue }
                tidy.staying.append(Stay(file: file, reason: .duplicate, duplicate: duplicate))
            } else {
                tidy.episodes.append(move)
            }
        }
        return tidy
    }

    @concurrent static func file(
        _ moves: [Move], in shows: URL, history: History = History(), suggestions: Suggestions = [:]
    ) async -> Int {
        var filed = 0
        for move in moves {
            let current = try? await plan(for: shows, history: history, suggestions: suggestions).episodes
            guard current?.contains(where: move.isSameMove) == true, (try? Library.move(move.source, to: move.destination)) != nil else { continue }
            filed += 1
        }
        return filed
    }

    static func result(filing count: Int, filed: Int) -> String? {
        let done = filed == 1 ? "1 file was filed." : "\(filed) files were filed."
        let failed = count - filed
        guard failed > 0 else { return count == 1 ? nil : done }
        let rest = failed == 1 ? "1 wasn’t. It changed, or it couldn’t be moved." : "\(failed) weren’t. They changed, or they couldn’t be moved."
        return count == 1 ? "The file wasn’t filed. It changed, or it couldn’t be moved." : "\(done) \(rest)"
    }

    private static func isListed(_ file: URL) -> Bool {
        Video.isVideo(file) && !Video.isSample(file)
    }

    private static func destination(of video: Video, in show: URL?, among folders: [URL], _ history: History) -> URL? {
        let name = video.release.show
        let matches = Library.matches(for: name, in: folders, history)
        let present = show.flatMap { Library.isSameYear(name, $0.lastPathComponent) ? $0 : nil }
        guard matches.count < 2, let folder = matches.first ?? present,
              show == nil || show == folder || history.choice(for: name) != nil,
              let season = try? Library.season(video.release.season, in: folder)
        else { return nil }
        return season.appending(path: Library.name(video, in: folder))
    }

    private func others(like video: Video, at target: URL) -> [Video] {
        let folder = target.deletingLastPathComponent()
        let planned = episodes.filter { $0.destination.deletingLastPathComponent() == folder }.map(\.source)
        let present = Library.files(in: folder).filter { $0.path != video.url.path && !planned.contains($0) }
        return (present + planned).compactMap(Video.init).filter {
            $0.release.season == video.release.season && $0.release.numbers.overlaps(video.release.numbers)
        }
    }
}

extension Tidy {
    func path(_ file: URL) -> String {
        file.pathComponents.dropFirst(root.pathComponents.count - 1).joined(separator: " › ")
    }

    static func title(_ file: URL) -> String {
        guard let release = Release(file.deletingPathExtension().lastPathComponent) else { return file.lastPathComponent }
        let last = release.numbers.count > 1 ? "–\(release.numbers.upperBound)" : ""
        return "\(release.show) S\(release.season) E\(release.numbers.lowerBound)\(last)"
    }
}
