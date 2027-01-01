import Foundation
import Observation

@MainActor @Observable final class Pictures {
    private var loaded: [URL: Data] = [:]

    func picture(of show: Show) -> Data? {
        show.posterLink.flatMap { loaded[$0] }
    }

    func load(_ show: Show) async {
        guard let link = show.posterLink, loaded[link] == nil, let data = await TMDB.picture(at: link) else { return }
        loaded[link] = data
    }
}
