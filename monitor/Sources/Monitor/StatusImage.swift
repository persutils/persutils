import AppKit

enum StatusImage {
    private struct Column {
        let lines: [String]
        let width: CGFloat
        var spacing: CGFloat = 6
        var alignedRight = false
    }

    private static var attributes: [NSAttributedString.Key: Any] {
        [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium), .foregroundColor: NSColor.black]
    }

    static func make(up: String, down: String, ssd: String, cpu: String, memory: String) -> NSImage {
        let speeds = [
            Column(lines: ["↑", "↓"], width: width("↑"), spacing: 2),
            Column(lines: [up, down], width: width("888.8M"), alignedRight: true),
        ]
        let columns = speeds + [("SSD", ssd), ("CPU", cpu), ("MEM", memory)].map { label, value in
            Column(lines: [label, value], width: max(width(label), width("100%")))
        }
        let total = columns.reduce(0) { $0 + $1.width + $1.spacing } - 6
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
