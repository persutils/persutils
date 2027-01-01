import Foundation

enum Trash {
    static func move(_ file: URL) throws -> URL {
        var place: NSURL?
        try FileManager.default.trashItem(at: file, resultingItemURL: &place)
        guard let place else { throw CocoaError(.fileWriteUnknown) }
        return place as URL
    }
}
