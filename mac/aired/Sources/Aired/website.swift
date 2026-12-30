import AppKit

@MainActor final class Website: NSObject {
    @objc func open() {
        do throws(FeedError) {
            guard let site = Feed.website(of: try Feed.savedLink()) else { throw .notSecure }
            if !NSWorkspace.shared.open(site) { showAlert("Open your browser, then try again.") }
        } catch {
            showAlert(error.message)
        }
    }

    private func showAlert(_ reason: String) {
        let alert = NSAlert()
        alert.messageText = "The Feed Website Didn’t Open"
        alert.informativeText = reason
        NSApp.activate()
        alert.runModal()
    }
}
