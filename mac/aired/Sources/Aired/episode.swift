import Foundation

struct Episode: Equatable, Sendable {
    let show: String
    let season: Int
    let number: Int
    let quality: String?
    let released: Date
    let magnet: URL

    var title: String { "\(show) S\(season) E\(number)" }

    var details: String {
        let day = released.formatted(.dateTime.weekday().day().month())
        return [quality, day].compactMap { $0 }.joined(separator: " · ")
    }

    init?(_ fields: [String: String]) {
        guard let name = fields["title"],
              let match = name.firstMatch(of: /^(.+?)[ ._-]+(?:[Ss](\d{1,4}) ?[Ee](\d{1,4})|(\d{1,4})x(\d{1,4}))(?!\d)/),
              let season = (match.2 ?? match.4).flatMap({ Int($0) }),
              let number = (match.3 ?? match.5).flatMap({ Int($0) }),
              let released = fields["pubDate"].flatMap(Self.date),
              let magnet = [fields["link"], fields["enclosure"]].compactMap({ $0 }).lazy.compactMap(Self.magnet).first
        else { return nil }
        show = fields["tv:show_name"] ?? String(match.1).replacing(/[._]/, with: " ")
        self.season = season
        self.number = number
        quality = name.firstMatch(of: /\d{3,4}p/).map { String($0.output) }
        self.released = released
        self.magnet = magnet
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
