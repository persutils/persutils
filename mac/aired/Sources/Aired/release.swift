import Foundation

struct Release: Hashable {
    let show: String
    let season: Int
    let numbers: ClosedRange<Int>

    init?(_ name: String) {
        guard let match = name.firstMatch(of: /^(.+?)[ ._-]+(?:[Ss](\d{1,4}) ?[Ee](\d{1,4})|(\d{1,4})x(\d{1,4}))(?!\d)/),
              let season = (match.2 ?? match.4).flatMap({ Int($0) }),
              let number = (match.3 ?? match.5).flatMap({ Int($0) })
        else { return nil }
        let rest = name[match.range.upperBound...]
        let last = rest.prefixMatch(of: /-?[Ee](\d{1,4})(?!\d)/).flatMap { Int($0.1) } ?? number
        show = String(match.1).replacing(/[._]/, with: " ")
        self.season = season
        numbers = number...max(number, last)
    }

    init?(video: URL) {
        guard let release = Release(video.deletingPathExtension().lastPathComponent)
            ?? Release(video.deletingLastPathComponent().lastPathComponent)
        else { return nil }
        self = release
    }

    static func year(_ show: String) -> String? {
        show.replacing(/\[[^\]]*\]/, with: "")
            .firstMatch(of: /[ ._]\(?((?:19|20)\d\d)\)?\s*$/)
            .map { String($0.1) }
    }

    static func fullKey(_ show: String) -> String {
        [key(show), year(show)].compactMap { $0 }.joined(separator: " ")
    }

    static func key(_ show: String) -> String {
        show.replacing(/\[[^\]]*\]/, with: "")
            .replacing(/[ ._]\(?(?:19|20)\d\d\)?\s*$/, with: "")
            .replacing("&", with: "and")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }
}
