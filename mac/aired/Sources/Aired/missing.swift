import Foundation

struct Gap: Hashable, Sendable {
    let folder: String
    let season: Int
    let numbers: ClosedRange<Int>

    var title: String {
        let last = numbers.count > 1 ? "–E\(numbers.upperBound)" : ""
        return "\(Library.title(of: folder)) S\(season) E\(numbers.lowerBound)\(last)"
    }
}

struct Gaps: Equatable, Sendable {
    private(set) var missing: [Gap] = []
    private(set) var hidden: [Gap] = []

    var isEmpty: Bool { missing.isEmpty && hidden.isEmpty }

    var count: Int { missing.reduce(0) { $0 + $1.numbers.count } }

    mutating func add(_ numbers: [Int], of folder: String, season: Int, _ history: History) {
        let isHidden = { history.hasSeen(season, $0, of: folder) }
        missing += Self.runs(numbers.filter { !isHidden($0) }, of: folder, season: season)
        hidden += Self.runs(numbers.filter(isHidden), of: folder, season: season)
    }

    private static func runs(_ numbers: [Int], of folder: String, season: Int) -> [Gap] {
        var runs: [ClosedRange<Int>] = []
        for number in numbers.sorted() {
            if let last = runs.last, last.upperBound == number - 1 {
                runs[runs.count - 1] = last.lowerBound...number
            } else {
                runs.append(number...number)
            }
        }
        return runs.map { Gap(folder: folder, season: season, numbers: $0) }
    }
}

extension Owned {
    func gaps(_ history: History) -> Gaps {
        var gaps = Gaps()
        for (folder, releases) in releases(history) {
            let seasons = Dictionary(grouping: releases.filter { $0.season > 0 }, by: \.season)
            for (season, releases) in seasons.sorted(by: { $0.key < $1.key }) {
                let owned = Set(releases.flatMap(\.numbers))
                guard let first = owned.min(), let last = owned.max() else { continue }
                gaps.add((first...last).filter { !owned.contains($0) }, of: folder, season: season, history)
            }
        }
        return gaps
    }
}
