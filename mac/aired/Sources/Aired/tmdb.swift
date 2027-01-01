import Foundation

struct Show: Hashable, Sendable {
    let id: Int
    let name: String
    let originalName: String
    let year: String?

    var title: String { year.map { "\(name) (\($0))" } ?? name }

    var page: URL? {
        var link = URLComponents()
        link.scheme = "https"
        link.host = "www.themoviedb.org"
        link.path = "/tv/\(id)"
        return link.url
    }

    var folderName: String {
        title.replacing(": ", with: " - ").replacing(/[<>:"\/\\|?*]/, with: "") + " [tmdbid-\(id)]"
    }
}

enum TMDBError: Error {
    case noKey, keyUnavailable, keyRefused, noAnswer, status(Int), unknownFormat

    var message: String {
        switch self {
        case .noKey: "No TMDB key saved"
        case .keyUnavailable: "Keychain didn’t share the TMDB key"
        case .keyRefused: "TMDB refused the key"
        case .noAnswer: "TMDB isn’t responding"
        case .status(let code): "TMDB isn’t responding (error \(code))"
        case .unknownFormat: "TMDB sent an unknown format"
        }
    }
}

enum TMDB {
    @concurrent static func shows(named name: String) async throws(TMDBError) -> [Show] {
        let link = try link(for: name, key: savedKey())
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForResource = 30
        let session = URLSession(configuration: settings)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(from: link) else { throw .noAnswer }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code != 401 else { throw .keyRefused }
        guard code == 200 else { throw .status(code) }
        guard let shows = shows(in: data) else { throw .unknownFormat }
        return shows
    }

    static func link(for name: String, key: String) throws(TMDBError) -> URL {
        var link = URLComponents()
        link.scheme = "https"
        link.host = "api.themoviedb.org"
        link.path = "/3/search/tv"
        link.queryItems = [
            URLQueryItem(name: "query", value: name.replacing(/\s\(?(?:19|20)\d\d\)?$/, with: "")),
            URLQueryItem(name: "api_key", value: key),
        ]
        guard let url = link.url else { throw .unknownFormat }
        return url
    }

    static func shows(in data: Data) -> [Show]? {
        struct Page: Decodable {
            struct Result: Decodable {
                let id: Int
                let name: String
                let originalName: String?
                let firstAirDate: String?
            }

            let results: [Result]
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try? decoder.decode(Page.self, from: data).results.map {
            let year = $0.firstAirDate.map { String($0.prefix(4)) }
            return Show(id: $0.id, name: $0.name, originalName: $0.originalName ?? $0.name, year: year == "" ? nil : year)
        }
    }

    static func exactMatch(for name: String, in shows: [Show]) -> Show? {
        let year = name.firstMatch(of: /\s\(?((?:19|20)\d\d)\)?$/).map { String($0.1) }
        let matches = shows.filter {
            [$0.name, $0.originalName].map(Release.key).contains(Release.key(name)) && (year == nil || $0.year == year)
        }
        return matches.count == 1 ? matches[0] : nil
    }

    private static func savedKey() throws(TMDBError) -> String {
        let key: String?
        do { key = try Keychain.text(for: "tmdb") } catch { throw .keyUnavailable }
        guard let key else { throw .noKey }
        return key
    }
}
