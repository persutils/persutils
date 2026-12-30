import AppKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private var episodes: [Episode] = []
    private var status = "Not checked yet"
    private var hasStarted = false
    private var isChecking = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.behavior = [.removalAllowed, .terminationOnRemoval]
        item.isVisible = true
        item.button?.image = NSImage(systemSymbolName: "tv", accessibilityDescription: "Aired")
        item.menu = menu
        showMenu()
        NotificationCenter.default.addObserver(
            self, selector: #selector(checkOnceVisible),
            name: NSWindow.didChangeScreenNotification, object: item.button?.window)
        checkOnceVisible()
    }

    @objc private func checkOnceVisible() {
        guard !hasStarted, item.button?.window?.screen != nil else { return }
        hasStarted = true
        check()
    }

    @objc private func check() {
        guard !isChecking else { return }
        isChecking = true
        status = "Checking…"
        showMenu()
        Task {
            do throws(FeedError) {
                episodes = try await Feed.episodes()
                status = "Last checked \(Date.now.formatted(date: .omitted, time: .shortened))"
            } catch {
                status = error.message
            }
            isChecking = false
            showMenu()
        }
    }

    private func showMenu() {
        menu.removeAllItems()
        if episodes.isEmpty {
            menu.addItem(withTitle: "No Episodes", action: nil, keyEquivalent: "")
        } else {
            menu.addItem(.sectionHeader(title: "Episodes"))
            for episode in episodes {
                let row = menu.addItem(withTitle: episode.title, action: nil, keyEquivalent: "")
                row.subtitle = episode.details
            }
        }
        menu.addItem(.separator())
        let checkNow = menu.addItem(withTitle: "Check Now", action: #selector(check), keyEquivalent: "")
        checkNow.target = self
        checkNow.subtitle = status
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Aired", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
