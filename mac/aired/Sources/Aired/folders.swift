import Foundation

enum Folders {
    static var shows: URL? {
        guard let bookmark = UserDefaults.standard.data(forKey: "shows") else { return nil }
        var isStale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, options: .withoutUI, bookmarkDataIsStale: &isStale)
        else { return nil }
        if isStale { try? choose(folder) }
        return folder
    }

    static var status: String {
        guard UserDefaults.standard.data(forKey: "shows") != nil else { return "Needed to file finished episodes" }
        guard let shows, canRead(shows) else { return "TV folder can’t be read" }
        return shows.lastPathComponent
    }

    static func choose(_ folder: URL) throws {
        UserDefaults.standard.set(try folder.bookmarkData(), forKey: "shows")
    }

    private static func canRead(_ folder: URL) -> Bool {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) != nil
    }
}

@MainActor final class FolderWatch {
    let folder: URL
    private let source: any DispatchSourceFileSystemObject

    init?(_ folder: URL, changed: @escaping @MainActor () -> Void) {
        let descriptor = open(folder.path(percentEncoded: false), O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        self.folder = folder
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { changed() } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
    }

    func stop() {
        source.cancel()
    }
}
