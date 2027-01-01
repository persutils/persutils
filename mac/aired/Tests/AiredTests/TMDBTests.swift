import Foundation
import Testing
@testable import Aired

private func show(_ id: Int, _ name: String, _ year: String? = "2025", original: String? = nil) -> Show {
    Show(id: id, name: name, originalName: original ?? name, year: year)
}

@Test func readsSearchResults() {
    let answer = """
        {"page": 1, "results": [
            {"id": 7, "name": "Night Ferry", "original_name": "Nattfärjan", "first_air_date": "2025-03-01", "poster_path": "/ferry.jpg"},
            {"id": 8, "name": "Low Tide", "first_air_date": "", "poster_path": null}
        ]}
        """
    var ferry = show(7, "Night Ferry", original: "Nattfärjan")
    ferry.poster = "/ferry.jpg"
    #expect(TMDB.shows(in: Data(answer.utf8)) == [ferry, show(8, "Low Tide", nil)])
    #expect(ferry.posterLink?.host() == "image.tmdb.org")
    #expect(ferry.posterLink?.path() == "/t/p/w500/ferry.jpg")
    #expect(show(8, "Low Tide").posterLink == nil)
    #expect(TMDB.shows(in: Data("sorry".utf8)) == nil)
}

@Test func searchesForTheNameWithoutItsYear() throws {
    let link = try TMDB.link(for: "Captain’s Log & Co (2024)", key: "sample")
    let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems
    #expect(items == [URLQueryItem(name: "query", value: "Captain’s Log & Co"), URLQueryItem(name: "api_key", value: "sample")])
    #expect(try TMDB.link(for: "1923", key: "sample").query()?.contains("query=1923") == true)
}

@Test func acceptsOnlyOneExactMatch() {
    let ferry = show(1, "Night Ferry"), older = show(2, "Night Ferry", "1998"), other = show(3, "The Night Ferry")
    #expect(TMDB.exactMatch(for: "night.ferry", in: [ferry, other]) == ferry)
    #expect(TMDB.exactMatch(for: "Night Ferry", in: [ferry, older]) == nil)
    #expect(TMDB.exactMatch(for: "Night Ferry (1998)", in: [ferry, older]) == older)
    #expect(TMDB.exactMatch(for: "Night Ferry", in: [other]) == nil)
    #expect(TMDB.exactMatch(for: "Nattfarjan", in: [show(4, "Night Ferry", original: "Nattfärjan")])?.id == 4)
}

@Test func namesFoldersForJellyfin() {
    #expect(show(1, "Night Ferry").folderName == "Night Ferry (2025) [tmdbid-1]")
    #expect(show(2, "Low Tide: Who/What?", nil).folderName == "Low Tide - WhoWhat [tmdbid-2]")
}
