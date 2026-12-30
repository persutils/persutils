import AppKit
import ServiceManagement

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private var episodes: [Episode]?
    private var history = History.saved()
    private var status = "Not checked yet"
    private var lastCheck: Date?
    private var isCheckWanted = true
    private var isSwitchedOut = false
    private var isChecking = false
    private var isAsleep = false
    private var watch: FolderWatch?
    private var isFiling = false
    private var isFilingWanted = false
    private var isTidying = false
    private let newShows = NewShows()
    private let website = Website()
    private var tidyStatus = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.behavior = [.removalAllowed, .terminationOnRemoval]
        item.isVisible = true
        item.menu = menu
        menu.delegate = self
        showMenu()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenChanged),
            name: NSWindow.didChangeScreenNotification, object: item.button?.window)
        let system = NSWorkspace.shared.notificationCenter
        system.addObserver(
            self, selector: #selector(displaySlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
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
    }

    @objc private func displaySlept() {
        isAsleep = true
        fileEpisodes()
    }

    @objc private func displayWoke() {
        isAsleep = false
        resume()
    }

    @objc private func userLeft() {
        isSwitchedOut = true
        fileEpisodes()
    }

    @objc private func userReturned() {
        isSwitchedOut = false
        resume()
    }

    private func resume() {
        isCheckWanted = true
        checkIfWanted()
        fileEpisodes()
    }

    @objc private func screenChanged() {
        checkIfWanted()
        fileEpisodes()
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
                episodes = latest
                history.update(for: latest)
                history.save()
                status = "Last checked \(Date.now.formatted(date: .omitted, time: .shortened))"
            } catch {
                status = error.message
            }
            isChecking = false
            showMenu()
            fileEpisodes()
        }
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
        fileEpisodes()
    }

    private func fileEpisodes() {
        let isPaused = isAsleep || isSwitchedOut || item.button?.window?.screen == nil
        let waiting = isPaused ? [] : (episodes ?? []).filter(history.isWaiting)
        guard !waiting.isEmpty, let shows = Folders.shows else {
            watch?.stop()
            watch = nil
            newShows.update([])
            return
        }
        if watch?.folder != shows {
            watch?.stop()
            watch = FolderWatch(shows) { [weak self] in self?.fileEpisodes() }
        }
        guard !isFiling else { return isFilingWanted = true }
        isFiling = true
        Task {
            let library = Library(shows: shows, history: history)
            let result = await library.file(waiting)
            history.record(result.outcomes)
            history.save()
            newShows.update(waiting.filter { history.filing(for: $0) == .noShowFolder })
            for (episode, show) in await newShows.findMatches() {
                do {
                    try addFolder(for: show, holding: episode, in: library)
                    isFilingWanted = true
                } catch {
                    newShows.report("The show folder wasn’t created")
                }
            }
            showMenu()
            if result.needsRetry { try? await Task.sleep(for: .seconds(10)) }
            isFiling = false
            let isDone = !(episodes ?? []).contains(where: history.isWaiting)
            if isFilingWanted || result.needsRetry || isDone {
                isFilingWanted = false
                fileEpisodes()
            }
        }
    }

    private func addFolder(for show: Show, holding episode: Episode, in library: Library) throws {
        try library.addFolder(for: show)
        history.link(episode.showKeys, to: show)
        history.save()
    }

    @objc private func chooseNewShow() {
        guard let shows = Folders.shows, let (episode, show) = newShows.choose() else { return }
        do {
            try addFolder(for: show, holding: episode, in: Library(shows: shows))
        } catch {
            showAlert("The Show Folder Wasn’t Created", error.localizedDescription)
        }
        fileEpisodes()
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
        fileEpisodes()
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
        let new = (episodes ?? []).filter(history.isNew)
        let earlier = (episodes ?? []).filter { !history.isNew($0) }
        item.button?.image = NSImage(
            systemSymbolName: new.isEmpty ? "tv" : "tv.fill",
            accessibilityDescription: new.isEmpty ? "Aired" : "Aired, new episodes")
        menu.removeAllItems()
        if episodes != nil, new.isEmpty {
            menu.addItem(withTitle: "No New Episodes", action: nil, keyEquivalent: "")
            menu.addItem(.separator())
        }
        addRows(new, under: "Download New")
        addRows(earlier, under: "Download Earlier")
        let checkNow = menu.addItem(withTitle: "Check Now", action: #selector(check), keyEquivalent: "")
        checkNow.target = self
        checkNow.subtitle = status
        menu.addItem(withTitle: "Open Feed Website", action: #selector(Website.open), keyEquivalent: "").target = website
        menu.addItem(.separator())
        let choose = menu.addItem(withTitle: "Choose TV Folder…", action: #selector(chooseShows), keyEquivalent: "")
        choose.target = self
        choose.subtitle = Folders.status
        let tidyAction = Folders.shows == nil ? nil : #selector(tidyShows)
        let tidy = menu.addItem(withTitle: "Tidy TV Folder…", action: tidyAction, keyEquivalent: "")
        tidy.target = self
        tidy.subtitle = tidyStatus
        if newShows.isWaiting {
            let action = newShows.canChoose ? #selector(chooseNewShow) : nil
            let chooseShow = menu.addItem(withTitle: "Choose Show…", action: action, keyEquivalent: "")
            chooseShow.target = self
            chooseShow.subtitle = newShows.status
        }
        let login = menu.addItem(withTitle: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "About Aired", action: #selector(showAbout), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit Aired", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    private func addRows(_ episodes: [Episode], under heading: String) {
        guard !episodes.isEmpty else { return }
        menu.addItem(.sectionHeader(title: heading))
        for episode in episodes {
            let row = menu.addItem(withTitle: episode.title, action: #selector(openEpisode), keyEquivalent: "")
            row.target = self
            row.representedObject = episode
            row.subtitle = episode.details + state(of: episode)
        }
        menu.addItem(.separator())
    }

    private func state(of episode: Episode) -> String {
        guard history.isOpened(episode) else { return "" }
        return " · " + (history.filing(for: episode)?.rawValue ?? "Opened")
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
