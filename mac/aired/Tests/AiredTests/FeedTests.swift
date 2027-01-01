import Foundation
import Testing
@testable import Aired

private func tag(_ name: String, _ text: String) -> String {
    "<\(name)>\(text)</\(name)>"
}

private func episodes(_ items: String) -> [Episode]? {
    FeedReader.episodes(in: Data("<rss xmlns:tv=\"urn:tv\">\(tag("channel", tag("title", "Feed") + items))</rss>".utf8))
}

private func item(
    _ title: String, day: String = "01", link: String = "magnet:?xt=urn:btih:example&amp;dn=a", extra: String = ""
) -> String {
    let date = tag("pubDate", "Tue, \(day) Dec 2026 10:00:00 +0000")
    return tag("item", tag("title", title) + tag("link", link) + date + extra)
}

@Test func readsAnEpisode() {
    let found = episodes(item("Night Ferry 2x05 1080p WEB"))?.first
    #expect(found?.title == "Night Ferry S2 E5")
    #expect(found?.quality == "1080p")
    #expect(found?.released == Date(timeIntervalSince1970: 1_796_119_200))
    #expect(found?.magnet.absoluteString == "magnet:?xt=urn:btih:example&dn=a")
}

@Test func readsOtherNameStyles() {
    #expect(episodes(item("Low.Tide.S03E08.720p.WEB"))?.first?.title == "Low Tide S3 E8")
    #expect(episodes(item("Salt &amp; Stone 1x02"))?.first?.title == "Salt & Stone S1 E2")
    #expect(episodes(item("Low Tide AU 3x08", extra: tag("tv:show_name", "Low Tide")))?.first?.show == "Low Tide")
    #expect(episodes(item("Station 19 2x03"))?.first?.title == "Station 19 S2 E3")
}

@Test func readsAMagnetFromTheEnclosure() {
    let enclosure = "<enclosure url=\"magnet:?xt=urn:btih:other\"/>"
    let found = episodes(item("Low Tide 1x01", link: "elsewhere", extra: enclosure))
    #expect(found?.first?.magnet.absoluteString == "magnet:?xt=urn:btih:other")
}

@Test func readsAMagnetFromItsOwnField() {
    let field = tag("torrent", tag("torrent:magnetURI", "magnet:?xt=urn:btih:own"))
    let found = episodes(item("Low Tide 1x01", link: "elsewhere", extra: field))
    #expect(found?.first?.magnet.absoluteString == "magnet:?xt=urn:btih:own")
    #expect(episodes(item("Low Tide 1x01", link: "elsewhere", extra: tag("torrent:magnetURI", "a magnet:?xt=urn:btih:b"))) == [])
}

@Test func skipsUnusableItems() {
    #expect(episodes(item("Night Ferry Season 2")) == [])
    #expect(episodes(item("Night Ferry 2x05", link: "elsewhere")) == [])
    #expect(episodes(tag("item", tag("title", "Night Ferry 2x05"))) == [])
}

@Test func keepsTheNewestReleaseOfEachEpisode() {
    let found = episodes(item("Low Tide 1x01 720p", day: "01") + item("Night Ferry 2x05", day: "08") + item("Low Tide 1x01 1080p", day: "15"))
        .map(Episode.newestFirst)
    #expect(found?.map(\.title) == ["Low Tide S1 E1", "Night Ferry S2 E5"])
    #expect(found?.first?.quality == "1080p")
}

@Test func rejectsOtherFormats() {
    #expect(FeedReader.episodes(in: Data(tag("html", "Sign in").utf8)) == nil)
    #expect(FeedReader.episodes(in: Data("<rss><channel>".utf8)) == nil)
    #expect(FeedReader.episodes(in: Data()) == nil)
}

@Test func limitsAutomaticChecks() {
    let check = Date(timeIntervalSince1970: 1_796_119_200)
    #expect(Feed.isDue(after: nil, at: check))
    #expect(!Feed.isDue(after: check, at: check.addingTimeInterval(29 * 60)))
    #expect(Feed.isDue(after: check, at: check.addingTimeInterval(30 * 60)))
}

@Test func opensTheFeedWebsiteWithoutThePrivatePart() throws {
    let link = try #require(URL(string: "https" + "://feed.example:8443/user/12345.rss?key=abc#top"))
    #expect(Feed.website(of: link)?.absoluteString == "https" + "://feed.example")
    #expect(Feed.website(of: try #require(URL(string: "feed.example/user/12345.rss"))) == nil)
}
