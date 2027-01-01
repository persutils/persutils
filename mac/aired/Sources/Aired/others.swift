import Foundation

struct Others: Sendable {
    typealias Answer = Result<[Episode], FeedError>

    private(set) var episodes: [Episode] = []
    private(set) var problem: String?
    private(set) var isComplete = true
    private var lists: [URL: [Episode]] = [:]

    var isEmpty: Bool { lists.isEmpty && problem == nil }

    mutating func update(_ answers: [URL: Answer]) {
        let earlier = lists
        lists = [:]
        for (link, answer) in answers { lists[link] = (try? answer.get()) ?? earlier[link] ?? [] }
        episodes = Episode.closestTo1080p(lists.values.flatMap { $0 })
        isComplete = answers.values.allSatisfy { (try? $0.get()) != nil }
        problem = Self.problem(in: Array(answers.values))
    }

    mutating func fail(_ error: FeedError) {
        isComplete = false
        problem = error.message
    }

    func unlisted(in main: [Episode]) -> [Episode] {
        episodes.filter { !main.contains(where: $0.isSame) }
    }

    func followed(in history: History) -> [Episode] {
        episodes.filter(history.isFollowing).reduce(into: []) { shows, episode in
            if !shows.contains(where: episode.isSameShow) { shows.append(episode) }
        }
    }

    func summary(listing count: Int, of total: Int) -> String {
        if let problem { return problem }
        if total == 0 { return "No episodes to download" }
        if count < total { return "Newest \(count) of \(total) episodes" }
        return total == 1 ? "1 episode" : "\(total) episodes"
    }

    private static func problem(in answers: [Answer]) -> String? {
        let silent = answers.count { $0.isSilent }
        if silent > 0 { return feeds(silent, of: answers.count) + (silent == 1 ? " isn’t responding" : " aren’t responding") }
        let unusable = answers.count { (try? $0.get())?.isEmpty != false }
        guard unusable > 0 else { return nil }
        return feeds(unusable, of: answers.count) + (unusable == 1 ? " has" : " have") + " no episodes Aired can open"
    }

    private static func feeds(_ count: Int, of total: Int) -> String {
        total == 1 ? "Feed" : "\(count) of \(total) feeds"
    }
}

private extension Others.Answer {
    var isSilent: Bool {
        switch self {
        case .failure(.noAnswer), .failure(.status): true
        default: false
        }
    }
}
