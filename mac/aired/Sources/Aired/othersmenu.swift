import AppKit

@MainActor enum OthersMenu {
    static func item(for others: Others, listing episodes: [Episode], row: (Episode) -> NSMenuItem) -> NSMenuItem {
        let newest = episodes.prefix(20)
        let list = NSMenu()
        list.items = newest.map(row)
        if newest.isEmpty { list.addItem(withTitle: "No Episodes", action: nil, keyEquivalent: "") }
        let item = NSMenuItem(title: "Other Feeds", action: nil, keyEquivalent: "")
        item.subtitle = others.summary(listing: newest.count, of: episodes.count)
        item.submenu = list
        return item
    }

    static func choices(
        _ title: String, _ subtitle: String, _ episodes: [Episode], named name: KeyPath<Episode, String>,
        action: Selector, target: AnyObject
    ) -> NSMenuItem {
        let list = NSMenu()
        for episode in episodes {
            let row = list.addItem(withTitle: episode[keyPath: name], action: action, keyEquivalent: "")
            row.target = target
            row.representedObject = episode
        }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.subtitle = subtitle
        item.submenu = list
        return item
    }
}
