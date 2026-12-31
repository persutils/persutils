import AppKit
import ServiceManagement

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private var episodes: [Episode]?
    private var history = History.saved()
    private var owned: Owned?
    private var status = "Not checked yet"
    private var lastCheck: Date?
    private var isCheckWanted = true
    private var isSwitchedOut = false
    private var isChecking = false
    private var isTidying = false
    private let website = Website()
    private let review = Review()
    private lazy var reviewWindow = ReviewWindow(review)
    private var tidyStatus = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.behavior = [.removalAllowed, .terminationOnRemoval]
        item.isVisible = true
        item.menu = menu
        menu.delegate = self
        NSApp.mainMenu = ReviewWindow.shortcuts
        showMenu()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenChanged),
            name: NSWindow.didChangeScreenNotification, object: item.button?.window)
        let system = NSWorkspace.shared.notificationCenter
        system.addObserver(
            self, selector: #selector(displayWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        system.addObserver(
            self, selector: #selector(userLeft), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        system.addObserver(
            self, selector: #selector(userReturned), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        checkIfWanted()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        showMenu()
        Task { await readLibrary() }
    }

    @objc private func displayWoke() {
        resume()
    }

    @objc private func userLeft() {
        isSwitchedOut = true
    }

    @objc private func userReturned() {
        isSwitchedOut = false
        resume()
    }

    private func resume() {
        isCheckWanted = true
        checkIfWanted()
    }

    @objc private func screenChanged() {
        checkIfWanted()
    }

    private func checkIfWanted() {
        guard isCheckWanted, !isSwitchedOut, item.button?.window?.screen != nil else { return }
        isCheckWanted = false
        if Feed.isDue(after: lastCheck) { check() }
    }

    @objc private func check() {
        guard !isChecking else { return }
        isChecking = true
        lastCheck = .now
        status = "Checking…"
        showMenu()
        Task {
            do throws(FeedError) {
                let latest = try await Feed.episodes()
                await readLibrary()
                episodes = latest
                history.update(for: latest)
                history.save()
                status = "Last checked \(Date.now.formatted(date: .omitted, time: .shortened))"
            } catch {
                status = error.message
            }
            isChecking = false
            showMenu()
        }
    }

    private func readLibrary() async {
        var latest: Owned?
        if let shows = Folders.shows { latest = try? await Owned.read(shows) }
        let hasNewFiles = await review.reload()
        guard latest != owned || hasNewFiles else { return }
        owned = latest
        if let latest {
            history.remember(latest.seen)
            history.save()
        }
        showMenu()
    }

    @objc private func showAgain(_ row: NSMenuItem) {
        guard let episode = row.representedObject as? Episode else { return }
        history.forget(episode)
        history.save()
        showMenu()
    }

    @objc private func openEpisode(_ row: NSMenuItem) {
        guard let episode = row.representedObject as? Episode else { return }
        guard NSWorkspace.shared.urlForApplication(toOpen: episode.magnet) != nil else {
            return showAlert("No App Opens Magnet Links", "Install a torrent app, then choose the episode again.")
        }
        guard NSWorkspace.shared.open(episode.magnet) else {
            return showAlert("The Torrent App Didn’t Open", "Open it yourself, then choose the episode again.")
        }
        history.markOpened(episode)
        history.save()
        showMenu()
    }

    @objc private func reviewFiles() {
        reviewWindow.show()
    }

    @objc private func showAbout() {
        About.show()
    }

    @objc private func chooseShows() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = Folders.shows
        panel.message = "Choose the TV folder that holds your show folders."
        panel.prompt = "Choose"
        NSApp.activate()
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        do {
            try Folders.choose(folder)
        } catch {
            return showAlert("The TV Folder Wasn’t Saved", error.localizedDescription)
        }
        showMenu()
        Task { await readLibrary() }
    }

    @objc private func tidyShows() {
        guard !isTidying, let shows = Folders.shows else { return }
        isTidying = true
        Task {
            defer { isTidying = false }
            do {
                let tidy = try await Tidy.plan(for: shows, history: history)
                guard await tidy.isConfirmed() else { return }
                let moved = await tidy.apply()
                tidyStatus = "Tidied \(moved) of \(Tidy.count(tidy.episodes.count))"
                await readLibrary()
            } catch {
                showAlert("The TV Folder Can’t Be Read", error.localizedDescription)
            }
        }
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            guard service.status == .requiresApproval else { return showAlert("Open at Login Didn’t Change", error.localizedDescription) }
        }
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    private func showAlert(_ title: String, _ advice: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = advice
        NSApp.activate()
        alert.runModal()
    }

    private func showMenu() {
        let missing = (episodes ?? []).filter { owned?.holds($0, history) != true }
        let available = missing.filter { !history.hasSeen($0) }
        let hasNew = available.contains(where: history.isNew)
        item.button?.image = NSImage(
            systemSymbolName: hasNew ? "tv.fill" : "tv",
            accessibilityDescription: hasNew ? "Aired, new episodes" : "Aired")
        menu.removeAllItems()
        addRows(available)
        if review.count > 0 {
            menu.addItem(.sectionHeader(title: "Needs Attention"))
            let title = review.count == 1 ? "Review 1 File…" : "Review \(review.count) Files…"
            menu.addItem(withTitle: title, action: #selector(reviewFiles), keyEquivalent: "").target = self
            menu.addItem(.separator())
        }
        let checkNow = menu.addItem(withTitle: "Check Now", action: #selector(check), keyEquivalent: "")
        checkNow.target = self
        checkNow.subtitle = status
        menu.addItem(withTitle: "Open Feed Website", action: #selector(Website.open), keyEquivalent: "").target = website
        addHidden(owned == nil ? [] : missing.filter(history.hasSeen))
        menu.addItem(.separator())
        let choose = menu.addItem(withTitle: "Choose TV Folder…", action: #selector(chooseShows), keyEquivalent: "")
        choose.target = self
        choose.subtitle = Folders.status
        let tidyAction = Folders.shows == nil ? nil : #selector(tidyShows)
        let tidy = menu.addItem(withTitle: "Tidy TV Folder…", action: tidyAction, keyEquivalent: "")
        tidy.target = self
        tidy.subtitle = tidyStatus
        let login = menu.addItem(withTitle: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "About Aired", action: #selector(showAbout), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit Aired", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    private func addRows(_ available: [Episode]) {
        guard !available.isEmpty else { return }
        menu.addItem(.sectionHeader(title: "Available"))
        if owned == nil {
            let warning = menu.addItem(withTitle: "Library Not Checked", action: nil, keyEquivalent: "")
            warning.subtitle = "May include episodes you have"
        }
        for episode in available {
            let row = menu.addItem(withTitle: episode.title, action: #selector(openEpisode), keyEquivalent: "")
            row.target = self
            row.representedObject = episode
            row.subtitle = episode.details + note(on: episode)
        }
        menu.addItem(.separator())
    }

    private func addHidden(_ hidden: [Episode]) {
        guard !hidden.isEmpty else { return }
        let list = NSMenu()
        for episode in hidden {
            let row = list.addItem(withTitle: episode.title, action: #selector(showAgain), keyEquivalent: "")
            row.target = self
            row.representedObject = episode
        }
        let parent = menu.addItem(withTitle: "Show Again", action: nil, keyEquivalent: "")
        parent.subtitle = "Episodes no longer in your TV folder"
        parent.submenu = list
    }

    private func note(on episode: Episode) -> String {
        if history.isOpened(episode) { return " · Opened" }
        return owned?.isNewShow(episode, history) == true ? " · New show" : ""
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
