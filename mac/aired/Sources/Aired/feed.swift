import Foundation
import Security

enum FeedError: Error {
    case noLink, linkRefused, notSecure, status(Int), noAnswer, unknownFormat

    var message: String {
        switch self {
        case .noLink: "No feed link saved"
        case .linkRefused: "Keychain didn’t share the feed link"
        case .notSecure: "The feed link must start with https"
        case .status(let code): "Feed isn’t responding (error \(code))"
        case .noAnswer: "Feed isn’t responding"
        case .unknownFormat: "Feed sent an unknown format"
        }
    }
}

enum Feed {
    static func isDue(after lastCheck: Date?, at date: Date = .now) -> Bool {
        guard let lastCheck else { return true }
        return date.timeIntervalSince(lastCheck) >= 30 * 60
    }

    @concurrent static func episodes() async throws(FeedError) -> [Episode] {
        let link = try savedLink()
        guard link.scheme == "https" else { throw .notSecure }
        let settings = URLSessionConfiguration.ephemeral
        settings.waitsForConnectivity = true
        settings.timeoutIntervalForResource = 30
        let session = URLSession(configuration: settings)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(from: link) else { throw .noAnswer }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw .status(code) }
        guard let episodes = FeedReader.episodes(in: data) else { throw .unknownFormat }
        return episodes
    }

    private static func savedLink() throws(FeedError) -> URL {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "com.github.persutils.aired",
            kSecAttrAccount: "feed",
            kSecReturnData: true,
        ]
        var result: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &result) {
        case errSecSuccess: break
        case errSecItemNotFound: throw .noLink
        default: throw .linkRefused
        }
        guard let data = result as? Data, let link = URL(string: String(decoding: data, as: UTF8.self)) else {
            throw .noLink
        }
        return link
    }
}
