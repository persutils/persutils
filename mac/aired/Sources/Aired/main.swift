import AppKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private var episodes: [Episode]?
    private var others = Others()
    private var owned: Owned?
    private var status = "Not checked yet"
    private var lastCheck: Date?
    private var isCheckWanted = true
    private var isSwitchedOut = false
    private var isChecking = false
    private var isMenuOpen = false
    private let website = Website()
    private let login = Login()
    private let review = Review()
    private var history: History {
        get { review.history }
        set { review.history = newValue }
    }
    private lazy var reviewWindow = ReviewWindow(review)

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.behavior = [.removalAllowed, .terminationOnRemoval]
        item.isVisible = true
        item.menu = menu
        menu.delegate = self
        NSApp.mainMenu = ReviewWindow.shortcuts
        review.afterFiling = { [weak self] in await self?.readLibrary() }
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

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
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
            async let other: Void = checkOthers()
            let isMainRead = await checkMain()
            showMenu()
            await other
            if isMainRead {
                history.update(for: (episodes ?? []) + others.episodes, isComplete: others.isComplete)
                history.save()
            }
            isChecking = false
            showMenu()
        }
    }

    private func checkMain() async -> Bool {
        do throws(FeedError) {
            let latest = try await Feed.episodes()
            await readLibrary()
            episodes = latest
            status = "Last checked \(Date.now.formatted(date: .omitted, time: .shortened))"
            return true
        } catch {
            status = error.message
            return false
        }
    }

    private func checkOthers() async {
        do throws(FeedError) {
            others.update(try await Feed.others())
        } catch {
            others.fail(error)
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

    @objc private func stopFollowing(_ row: NSMenuItem) {
        guard let episode = row.representedObject as? Episode else { return }
        history.stopFollowing(episode)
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
        if others.unlisted(in: episodes ?? []).contains(where: episode.isSame) { history.follow(episode) }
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

    private func showAlert(_ title: String, _ advice: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = advice
        NSApp.activate()
        alert.runModal()
    }

    private func showMenu() {
        let missing = notOwned(episodes ?? [])
        let missingOthers = notOwned(others.unlisted(in: episodes ?? []))
        let available = (missing + missingOthers.filter(history.isFollowing))
            .filter { !history.hasSeen($0) }
            .sorted { $0.released > $1.released }
        let unfollowed = missingOthers.filter { !history.hasSeen($0) && !history.isFollowing($0) }
        let hasNew = available.contains(where: history.isNew)
        item.button?.image = NSImage(
            systemSymbolName: hasNew ? "tv.fill" : "tv",
            accessibilityDescription: hasNew ? "Aired, new episodes" : "Aired")
        guard !isMenuOpen else { return }
        menu.removeAllItems()
        addRows(available)
        if review.count > 0 {
            menu.addItem(.sectionHeader(title: "Needs Attention"))
            let title = review.count == 1 ? "Review 1 File…" : "Review \(review.count) Files…"
            menu.addItem(withTitle: title, action: #selector(reviewFiles), keyEquivalent: "").target = self
            menu.addItem(.separator())
        }
        if !others.isEmpty {
            menu.addItem(OthersMenu.item(for: others, listing: unfollowed, row: row))
            let followed = others.followed(in: history)
            if !followed.isEmpty {
                menu.addItem(OthersMenu.choices(
                    "Stop Following", "Shows you downloaded from other feeds", followed, named: \.show,
                    action: #selector(stopFollowing), target: self))
            }
            menu.addItem(.separator())
        }
        let checkNow = menu.addItem(withTitle: "Check Now", action: #selector(check), keyEquivalent: "")
        checkNow.target = self
        checkNow.subtitle = status
        menu.addItem(withTitle: "Open Feed Website", action: #selector(Website.open), keyEquivalent: "").target = website
        let hidden = owned == nil ? [] : (missing + missingOthers).filter(history.hasSeen)
        if !hidden.isEmpty {
            menu.addItem(OthersMenu.choices(
                "Show Again", "Episodes no longer in your TV folder", hidden, named: \.title,
                action: #selector(showAgain), target: self))
        }
        menu.addItem(.separator())
        let choose = menu.addItem(withTitle: "Choose TV Folder…", action: #selector(chooseShows), keyEquivalent: "")
        choose.target = self
        choose.subtitle = Folders.status
        menu.addItem(login.item)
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
            menu.addItem(row(for: episode))
        }
        menu.addItem(.separator())
    }

    private func row(for episode: Episode) -> NSMenuItem {
        let row = NSMenuItem(title: episode.title, action: #selector(openEpisode), keyEquivalent: "")
        row.target = self
        row.representedObject = episode
        row.subtitle = episode.details + note(on: episode)
        return row
    }

    private func notOwned(_ episodes: [Episode]) -> [Episode] {
        episodes.filter { owned?.holds($0, history) != true }
    }

    private func note(on episode: Episode) -> String {
        let followed = others.episodes.contains(episode) && history.isFollowing(episode) ? " · Followed" : ""
        if history.isOpened(episode) { return " · Opened" + followed }
        if !followed.isEmpty { return followed }
        return owned?.isNewShow(episode, history) == true ? " · New show" : ""
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
