import Foundation

final class FeedReader: NSObject, XMLParserDelegate {
    private var isFeed = false
    private var items: [[String: String]] = []
    private var fields: [String: String]?
    private var text = ""

    static func episodes(in data: Data) -> [Episode]? {
        let reader = FeedReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse(), reader.isFeed else { return nil }
        return reader.items.compactMap(Episode.init)
    }

    func parser(
        _ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
        qualifiedName: String?, attributes: [String: String]
    ) {
        text = ""
        switch element {
        case "rss": isFeed = true
        case "item": fields = [:]
        case "enclosure": fields?["enclosure"] = attributes["url"]
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        text += String(decoding: block, as: UTF8.self)
    }

    func parser(
        _ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?
    ) {
        if element == "item" {
            fields.map { items.append($0) }
            fields = nil
        } else if element != "enclosure" {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = element.hasSuffix(":magnetURI") ? "magnetURI" : element
            if !value.isEmpty { fields?[name] = value }
        }
        text = ""
    }
}
