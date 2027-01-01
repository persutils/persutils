import Foundation
import Observation

@MainActor @Observable final class ShowPicker: Identifiable {
    enum Choice: Hashable {
        case show(Show), folder(String)
    }

    let show: String
    let file: String
    let pictures = Pictures()
    var choice: Choice?
    private(set) var query: String
    private(set) var found: [Show] = []
    private(set) var folders: [String] = []
    private(set) var status: String?
    private(set) var isCreating = false
    private let shows: URL

    init(show: String, file: String, shows: URL) {
        self.show = show
        self.file = file
        self.shows = shows
        query = show
    }

    var newFolder: String? {
        guard case .show(let show) = choice else { return nil }
        let code = History.folderCode(show.folderName)
        return folders.contains { History.folderCode($0) == code } ? nil : show.folderName
    }

    var chosenFolder: String? {
        switch choice {
        case .folder(let name): name
        case .show(let show): folders.first { History.folderCode($0) == History.folderCode(show.folderName) }
        case nil: nil
        }
    }

    func load() async {
        folders = (try? await Library.showFolders(in: shows)) ?? []
        await search(for: query)
    }

    func search(for text: String) async {
        let text = text.trimmingCharacters(in: .whitespaces)
        query = text
        found = []
        if case .show = choice { choice = nil }
        guard !text.isEmpty else { return status = nil }
        status = "Searching…"
        do throws(TMDBError) {
            let answer = try await TMDB.shows(named: text)
            guard query == text else { return }
            found = answer
            status = answer.isEmpty ? "No shows found" : nil
        } catch {
            guard query == text else { return }
            status = error.message
        }
    }

    func folder() async -> String? {
        guard !isCreating else { return nil }
        guard case .show(let show) = choice else { return chosenFolder }
        isCreating = true
        defer { isCreating = false }
        do {
            return try await Library.addFolder(for: show, in: shows)
        } catch {
            status = "The folder wasn’t created. \(error.localizedDescription)"
            return nil
        }
    }
}
