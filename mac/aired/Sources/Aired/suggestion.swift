import Foundation

extension Tidy {
    typealias Suggestions = [String: Show]

    static func suggestion(for video: Video, _ show: Show, among folders: [URL], in root: URL) -> Move? {
        guard let folder = Library.folder(for: show, among: folders, in: root),
              let season = try? Library.season(video.release.season, in: folder)
        else { return nil }
        var move = Move(source: video.url, destination: season.appending(path: Library.name(video, in: folder)))
        move.show = show
        move.newFolder = folders.contains(folder) ? nil : folder.lastPathComponent
        return move
    }
}

extension Library {
    static func folder(for show: Show, among folders: [URL], in root: URL) -> URL? {
        let code = History.folderCode(show.folderName)
        if let present = folders.first(where: { History.folderCode($0.lastPathComponent) == code }) { return present }
        let alike = matches(for: show.title, in: folders, History()).filter { !$0.lastPathComponent.contains("[tmdbid-") }
        guard alike.count < 2 else { return nil }
        return alike.first ?? root.appending(path: show.folderName, directoryHint: .isDirectory)
    }
}
