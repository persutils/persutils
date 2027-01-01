import AppKit
import SwiftUI

@MainActor final class ReviewWindow: NSObject, NSWindowDelegate {
    private let review: Review
    private var window: NSWindow?
    private var isRefreshing = false

    static var shortcuts: NSMenu {
        let list = NSMenu(title: "Window")
        list.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        list.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        let menu = NSMenu()
        menu.addItem(withTitle: "Window", action: nil, keyEquivalent: "").submenu = list
        return menu
    }

    init(_ review: Review) {
        self.review = review
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        review.clearResult()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        refresh()
        Task { await review.suggestShows() }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refresh()
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        if isVisible { refresh() }
    }

    private var isVisible: Bool {
        window?.occlusionState.contains(.visible) == true && CGDisplayIsAsleep(CGMainDisplayID()) == 0
    }

    private func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        Task {
            repeat {
                await review.reload()
                if review.isWaiting { try? await Task.sleep(for: .seconds(5)) }
            } while review.isWaiting && isVisible
            isRefreshing = false
        }
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: ReviewView(review: review)))
        window.title = "Aired"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(NSSize(width: 760, height: 480))
        window.center()
        return window
    }
}
