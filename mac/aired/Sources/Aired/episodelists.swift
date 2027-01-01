import Foundation

struct EpisodeLists {
    let available: [Episode]
    let unfollowed: [Episode]
    let hidden: [Episode]
    private let others: Others
    private let owned: Owned?
    private let history: History

    init(main: [Episode], others: Others, owned: Owned?, history: History) {
        self.others = others
        self.owned = owned
        self.history = history
        let isMissing = { (episode: Episode) in owned?.holds(episode, history) != true }
        let missing = main.filter(isMissing)
        let missingOthers = others.unlisted(in: main).filter(isMissing)
        available = (missing + missingOthers.filter(history.isFollowing))
            .filter { !history.hasSeen($0) }
            .sorted { $0.released > $1.released }
        unfollowed = missingOthers.filter { !history.hasSeen($0) && !history.isFollowing($0) }
        hidden = owned == nil ? [] : (missing + missingOthers).filter(history.hasSeen)
    }

    var hasNew: Bool { available.contains(where: history.isNew) }

    func details(of episode: Episode) -> String {
        episode.details + note(on: episode)
    }

    private func note(on episode: Episode) -> String {
        let followed = others.episodes.contains(episode) && history.isFollowing(episode) ? " · Followed" : ""
        if history.isOpened(episode) { return " · Opened" + followed }
        if !followed.isEmpty { return followed }
        return owned?.isNewShow(episode, history) == true ? " · New show" : ""
    }
}
