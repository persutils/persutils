import AppKit

enum About {
    @MainActor static func show() {
        let credits = NSMutableAttributedString()
        if let logo = Bundle.main.image(forResource: "tmdb") {
            logo.size = NSSize(width: 120, height: 120 * logo.size.height / logo.size.width)
            let attachment = NSTextAttachment()
            attachment.image = logo
            credits.append(NSAttributedString(attachment: attachment))
            credits.append(NSAttributedString(string: "\n\n"))
        }
        credits.append(NSAttributedString(
            string: "This product uses the TMDB API but is not endorsed or certified by TMDB.\n",
            attributes: [.foregroundColor: NSColor.labelColor]))
        var site = URLComponents()
        site.scheme = "https"
        site.host = "www.themoviedb.org"
        if let link = site.url {
            credits.append(NSAttributedString(string: "themoviedb.org", attributes: [.link: link]))
        }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let everything = NSRange(location: 0, length: credits.length)
        credits.addAttributes([.paragraphStyle: style, .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)], range: everything)
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}
