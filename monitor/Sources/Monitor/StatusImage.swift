import AppKit

enum StatusImage {
    private struct Column {
        let lines: [String]
        let width: CGFloat
        var spacing: CGFloat = 4
        var alignedRight = false
    }

    private static var attributes: [NSAttributedString.Key: Any] {
        [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium), .foregroundColor: NSColor.black]
    }

    static func make(up: String, down: String, ssd: String, cpu: String, memory: String) -> NSImage {
        let speeds = [
            Column(lines: ["↑", "↓"], width: width("↑"), spacing: 1),
            Column(lines: [up, down], width: max(width("999M"), width("9.9M")), alignedRight: true),
        ]
        let columns = speeds + [("SSD", ssd), ("CPU", cpu), ("MEM", memory)].map { label, value in
            let shown = value == "100%" ? "100" : value
            return Column(lines: [label, shown], width: max(width(label), width("99%")))
        }
        let total = columns.reduce(0) { $0 + $1.width + $1.spacing } - 4
        let image = NSImage(size: NSSize(width: ceil(total), height: 22), flipped: false) { _ in
            var x: CGFloat = 0
            for column in columns {
                for (text, y) in zip(column.lines, [10.0, 0.0]) {
                    let offset = column.alignedRight ? column.width - Self.width(text) : 0
                    (text as NSString).draw(at: NSPoint(x: x + offset, y: y), withAttributes: Self.attributes)
                }
                x += column.width + column.spacing
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Upload \(up), download \(down), SSD \(ssd), CPU \(cpu), memory \(memory)"
        return image
    }

    private static func width(_ text: String) -> CGFloat {
        (text as NSString).size(withAttributes: attributes).width
    }
}
