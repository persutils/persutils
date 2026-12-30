import AppKit

extension Timer {
    @MainActor static func repeating(
        every interval: TimeInterval, tolerance: TimeInterval, target: Any, _ action: Selector
    ) -> Timer {
        let timer = Timer(timeInterval: interval, target: target, selector: action, userInfo: nil, repeats: true)
        timer.tolerance = tolerance
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}

extension NSView {
    func menuItem() -> NSMenuItem {
        let item = NSMenuItem()
        item.view = self
        return item
    }
}

final class SectionView: NSView {
    override var isFlipped: Bool { true }

    init(_ groups: [[NSView]]) {
        super.init(frame: .zero)
        var size = NSSize.zero
        for row in groups.joined() {
            row.setFrameOrigin(NSPoint(x: 0, y: size.height))
            addSubview(row)
            size.width = max(size.width, row.frame.width)
            size.height += row.frame.height
        }
        setFrameSize(size)
    }

    required init?(coder: NSCoder) { nil }
}

final class SeparatorRow: NSView {
    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 260, height: 11))
        let line = NSBox(frame: NSRect(x: 14, y: 5, width: 232, height: 1))
        line.boxType = .separator
        addSubview(line)
    }

    required init?(coder: NSCoder) { nil }
}

final class ColumnsView: NSView {
    override var isFlipped: Bool { true }

    init(_ left: NSView, _ right: NSView) {
        let gap: CGFloat = 21
        let height = max(left.frame.height, right.frame.height)
        super.init(frame: NSRect(x: 0, y: 0, width: left.frame.width + gap + right.frame.width, height: height))
        left.setFrameOrigin(.zero)
        right.setFrameOrigin(NSPoint(x: left.frame.width + gap, y: 0))
        let line = NSBox(frame: NSRect(x: left.frame.width + 10, y: 6, width: 1, height: height - 12))
        line.boxType = .separator
        [left, right, line].forEach { addSubview($0) }
    }

    required init?(coder: NSCoder) { nil }
}

final class HeadingRow: NSView {
    init(_ title: String, symbol: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        let icon = NSImageView(frame: NSRect(x: 14, y: 4, width: 16, height: 16))
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        let label = NSTextField(labelWithString: title)
        label.frame = NSRect(x: 36, y: 4, width: 210, height: 17)
        label.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        addSubview(icon)
        addSubview(label)
    }

    required init?(coder: NSCoder) { nil }
}

final class InfoRow: NSView {
    private let name = NSTextField(labelWithString: "")
    private let value = NSTextField(labelWithString: "")
    private let icon = NSImageView(frame: NSRect(x: 14, y: 3, width: 16, height: 16))

    init(_ title: String, indented: Bool = false) {
        super.init(frame: NSRect(x: 0, y: 0, width: 260, height: 22))
        name.frame = NSRect(x: indented ? 36 : 14, y: 3, width: indented ? 148 : 170, height: 17)
        name.lineBreakMode = .byTruncatingMiddle
        value.frame = NSRect(x: 116, y: 3, width: 130, height: 17)
        value.alignment = .right
        name.font = .menuFont(ofSize: 0)
        value.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        addSubview(icon)
        addSubview(name)
        addSubview(value)
        show(title, "")
    }

    required init?(coder: NSCoder) { nil }

    func show(_ title: String, _ text: String, icon image: NSImage? = nil) {
        icon.image = image
        name.stringValue = title
        value.stringValue = text
    }
}

@MainActor final class ActivityMonitor: NSObject {
    private static let shared = ActivityMonitor()

    static func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Open Activity Monitor", action: #selector(ActivityMonitor.launch), keyEquivalent: "")
        item.target = shared
        return item
    }

    @objc private func launch() {
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") else { return }
        workspace.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
