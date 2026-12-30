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
