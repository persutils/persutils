import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let host = mach_host_self()

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.behavior = [.removalAllowed, .terminationOnRemoval]
        item.isVisible = true
        item.button?.image = NSImage(systemSymbolName: "memorychip", accessibilityDescription: "Memory")
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

        let menu = NSMenu()
        menu.addItem(withTitle: "Quit Monitor", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu

        update()
        let timer = Timer(timeInterval: 2, target: self, selector: #selector(update), userInfo: nil, repeats: true)
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func update() {
        item.button?.title = memoryUsed().map { "\($0)%" } ?? "–"
    }

    private func memoryUsed() -> Int? {
        var statistics = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &statistics) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let app = UInt64(statistics.internal_page_count) - UInt64(statistics.purgeable_count)
        let pages = app + UInt64(statistics.wire_count) + UInt64(statistics.compressor_page_count)
        let used = Double(pages) * Double(sysconf(_SC_PAGESIZE))
        return Int((used / Double(ProcessInfo.processInfo.physicalMemory) * 100).rounded())
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
