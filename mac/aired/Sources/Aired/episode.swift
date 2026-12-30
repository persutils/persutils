import Foundation

struct Episode: Hashable, Sendable {
    let show: String
    let season: Int
    let number: Int
    let quality: String?
    let released: Date
    let magnet: URL
    let showKeys: Set<String>

    var title: String { "\(show) S\(season) E\(number)" }

    var details: String {
        let day = released.formatted(.dateTime.weekday().day().month())
        return [quality, day].compactMap { $0 }.joined(separator: " · ")
    }

    init?(_ fields: [String: String]) {
        guard let name = fields["title"],
              let release = Release(name),
              let released = fields["pubDate"].flatMap(Self.date),
              let magnet = [fields["link"], fields["enclosure"]].compactMap({ $0 }).lazy.compactMap(Self.magnet).first
        else { return nil }
        show = fields["tv:show_name"] ?? release.show
        season = release.season
        number = release.numbers.lowerBound
        quality = name.firstMatch(of: /\d{3,4}p/).map { String($0.output) }
        self.released = released
        self.magnet = magnet
        let torrent = URLComponents(url: magnet, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "dn" }?.value
        let torrentShow = torrent.flatMap { Release($0.replacing("+", with: " "))?.show }
        showKeys = Set([show, release.show, torrentShow].compactMap { $0.map(Release.key) })
    }

    static func newestFirst(_ episodes: [Episode]) -> [Episode] {
        var seen: Set<String> = []
        return episodes
            .sorted { $0.released > $1.released }
            .filter { seen.insert($0.title.lowercased()).inserted }
    }

    private static func date(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return formatter.date(from: text)
    }

    private static func magnet(_ text: String) -> URL? {
        URL(string: text).flatMap { $0.scheme == "magnet" && text.contains("xt=urn:btih:") ? $0 : nil }
    }
}
