import AppKit

@MainActor final class NewShows {
    private var matches: [String: [Show]] = [:]
    private var unknown: [Episode] = []
    private var problem: String?

    var isWaiting: Bool { !unknown.isEmpty }

    var canChoose: Bool { nextChoice != nil }

    var status: String {
        let choices = Set(unknown.map(\.show)).count { matches[$0]?.isEmpty == false }
        if choices > 0 { return choices == 1 ? "1 new show needs your choice" : "\(choices) new shows need your choice" }
        return problem ?? "No match on TMDB"
    }

    func report(_ problem: String) {
        self.problem = problem
    }

    func update(_ episodes: [Episode]) {
        unknown = episodes
    }

    func findMatches() async -> [Episode: Show] {
        problem = nil
        var found: [Episode: Show] = [:]
        for episode in unknown {
            if matches[episode.show] == nil {
                do throws(TMDBError) {
                    matches[episode.show] = try await TMDB.shows(named: episode.show)
                } catch {
                    problem = error.message
                    break
                }
            }
            found[episode] = TMDB.exactMatch(for: episode.show, in: matches[episode.show] ?? [])
        }
        return found
    }

    func choose() -> (Episode, Show)? {
        guard let episode = nextChoice, let shows = matches[episode.show] else { return nil }
        let list = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 300, height: 26), pullsDown: false)
        for show in shows {
            list.menu?.addItem(withTitle: show.title, action: nil, keyEquivalent: "")
        }
        let alert = NSAlert()
        alert.messageText = "Which “\(episode.show)” Is This?"
        alert.informativeText = "Aired will create a folder for the show and file its episode there."
        alert.accessoryView = list
        alert.addButton(withTitle: "Create Folder")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn, shows.indices.contains(list.indexOfSelectedItem) else { return nil }
        return (episode, shows[list.indexOfSelectedItem])
    }

    private var nextChoice: Episode? {
        unknown.first { matches[$0.show]?.isEmpty == false }
    }
}
