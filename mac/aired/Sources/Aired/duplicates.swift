import Foundation

extension Tidy {
    struct Copy: Hashable, Sendable {
        let file: URL
        let size: Int
        let changed: Date
        let numbers: ClosedRange<Int>

        init(_ video: Video) {
            file = video.url
            size = video.size
            changed = video.changed
            numbers = video.release.numbers
        }

        var details: String {
            let quality = file.lastPathComponent.firstMatch(of: /\d{3,4}p/).map { String($0.output) }
            let day = changed.formatted(date: .abbreviated, time: .omitted)
            return [quality, Int64(size).formatted(.byteCount(style: .file)), day].compactMap { $0 }.joined(separator: " · ")
        }
    }

    struct Duplicate: Hashable, Sendable {
        let file: Copy
        let others: [Copy]
        let destination: URL

        var copies: [Copy] { [file] + others }

        func isSamePair(as other: Duplicate) -> Bool {
            copies.count == 2 && Set(copies.map(\.file)) == Set(other.copies.map(\.file))
        }

        func rival(of copy: Copy) -> Copy? {
            guard copies.count == 2, let rival = copies.first(where: { $0 != copy }) else { return nil }
            let isCovered = copy.numbers.contains(rival.numbers.lowerBound) && copy.numbers.contains(rival.numbers.upperBound)
            return isCovered ? rival : nil
        }
    }

    enum Outcome: Equatable {
        case kept, replaced, changed, noTrash(String), putBack, leftInTrash

        var message: String {
            switch self {
            case .kept: "The other file is in the Trash."
            case .replaced: "The file was filed. The other one is in the Trash."
            case .changed: "Nothing was moved, because one of the files changed."
            case .noTrash(let reason): "Nothing was moved, because the other file couldn’t go to the Trash. \(reason)"
            case .putBack: "The file couldn’t be filed, so the other one was put back."
            case .leftInTrash: "The file couldn’t be filed. The other one is still in the Trash."
            }
        }
    }

    @concurrent static func keep(
        _ copy: Copy, of duplicate: Duplicate, in shows: URL, history: History = History(),
        suggestions: Suggestions = [:], trash: @Sendable (URL) throws -> URL = Trash.move
    ) async -> Outcome {
        let current = try? await plan(for: shows, history: history, suggestions: suggestions)
        guard current?.staying.contains(where: { $0.duplicate == duplicate }) == true,
              let rival = duplicate.rival(of: copy), Video(rival.file)?.isFinished == true
        else { return .changed }
        let companions = Library.companions(of: rival.file).map(\.0)
        let place: URL
        do {
            place = try trash(rival.file)
        } catch {
            return .noTrash(error.localizedDescription)
        }
        guard copy == duplicate.file else {
            for companion in companions { _ = try? trash(companion) }
            return .kept
        }
        let left = companions.compactMap { companion in (try? trash(companion)).map { (from: companion, to: $0) } }
        let isInPlace = copy.file.path == duplicate.destination.path
        if isInPlace || (try? Library.move(copy.file, to: duplicate.destination)) != nil { return .replaced }
        for (from, to) in left { try? FileManager.default.moveItem(at: to, to: from) }
        return (try? FileManager.default.moveItem(at: place, to: rival.file)) == nil ? .leftInTrash : .putBack
    }
}
