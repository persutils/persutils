import Foundation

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
        Episode.newestFirst(try await episodes(at: try savedLink()))
    }

    @concurrent static func others() async throws(FeedError) -> [URL: Others.Answer] {
        let text: String?
        do { text = try Keychain.text(for: "other-feeds") } catch { throw .linkRefused }
        return await withTaskGroup(of: (URL, Others.Answer).self) { group in
            for link in links(in: text ?? "") {
                group.addTask {
                    do throws(FeedError) {
                        return (link, .success(try await episodes(at: link)))
                    } catch {
                        return (link, .failure(error))
                    }
                }
            }
            return await group.reduce(into: [URL: Others.Answer]()) { $0[$1.0] = $1.1 }
        }
    }

    static func links(in text: String) -> Set<URL> {
        Set(text.split(separator: " ").compactMap { URL(string: String($0)) })
    }

    private static func episodes(at link: URL) async throws(FeedError) -> [Episode] {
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

    static func website(of link: URL) -> URL? {
        guard link.scheme == "https", let host = link.host() else { return nil }
        var site = URLComponents()
        site.scheme = "https"
        site.host = host
        return site.url
    }

    static func savedLink() throws(FeedError) -> URL {
        let text: String?
        do { text = try Keychain.text(for: "feed") } catch { throw .linkRefused }
        guard let link = text.flatMap({ URL(string: $0) }) else { throw .noLink }
        return link
    }
}
