import AppKit
import ServiceManagement

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let host = mach_host_self()
    private lazy var networkMenu = NetworkMenu()
    private lazy var diskMenu = DiskMenu()
    private lazy var cpuMenu = CPUMenu()
    private lazy var memoryMenu = MemoryMenu(host: host)
    private var previousTicks: [natural_t]?
    private var sampler = NetworkSampler()
    private var disk: Int?
    private var timers: [Timer] = []
    private var displayAsleep = false
    private var switchedOut = false
    private let loginItem = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.behavior = [.removalAllowed, .terminationOnRemoval]
        item.isVisible = true

        let menu = NSMenu()
        let sections = [
            ("Network", "arrow.up.arrow.down", networkMenu.menu),
            ("Disk", "internaldrive", diskMenu.menu),
            ("CPU", "cpu", cpuMenu.menu),
            ("Memory", "memorychip", memoryMenu.menu),
        ]
        for (title, symbol, submenu) in sections {
            let section = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
            section.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            section.preferredImageVisibility = .visible
            section.submenu = submenu
        }
        menu.addItem(.separator())
        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(withTitle: "Quit Monitor", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.delegate = self
        item.menu = menu

        item.button?.image = StatusImage.make(up: "–", down: "–", ssd: "–", cpu: "–", memory: "–")

        NotificationCenter.default.addObserver(
            self, selector: #selector(visibilityChanged),
            name: NSWindow.didChangeScreenNotification, object: item.button?.window)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(
            self, selector: #selector(displaySlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(
            self, selector: #selector(displayWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        workspace.addObserver(
            self, selector: #selector(userLeft), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        workspace.addObserver(
            self, selector: #selector(userReturned), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        visibilityChanged()
    }

    func menuWillOpen(_ menu: NSMenu) {
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        cpuMenu.preload()
        memoryMenu.preload()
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
            NSApp.presentError(error)
        }
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    @objc private func displaySlept() {
        displayAsleep = true
        visibilityChanged()
    }

    @objc private func displayWoke() {
        displayAsleep = false
        visibilityChanged()
    }

    @objc private func userLeft() {
        switchedOut = true
        visibilityChanged()
    }

    @objc private func userReturned() {
        switchedOut = false
        visibilityChanged()
    }

    @objc private func visibilityChanged() {
        if displayAsleep || switchedOut || item.button?.window?.screen == nil {
            timers.forEach { $0.invalidate() }
            timers = []
            previousTicks = nil
            networkMenu.clearHistory()
            cpuMenu.clearHistory()
            memoryMenu.clearHistory()
            sampler = NetworkSampler()
        } else if timers.isEmpty {
            updateDisk()
            update()
            timers = [
                schedule(every: 2, tolerance: 0.5, #selector(update)),
                schedule(every: 30, tolerance: 3, #selector(updateDisk)),
            ]
        }
    }

    private func schedule(every interval: TimeInterval, tolerance: TimeInterval, _ action: Selector) -> Timer {
        let timer = Timer(timeInterval: interval, target: self, selector: action, userInfo: nil, repeats: true)
        timer.tolerance = tolerance
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    @objc private func update() {
        let speed = sampler.speed()
        networkMenu.show(down: speed?.down, up: speed?.up)
        let before = previousTicks
        let cpu = cpuUsed()
        if let before, let previousTicks {
            cpuMenu.record(Calculations.cpuShares(ticks: previousTicks, previous: before))
        }
        let memory = Memory(host: host)?.percentUsed
        memoryMenu.record(memory)
        item.button?.image = StatusImage.make(
            up: Calculations.rateText(speed?.up),
            down: Calculations.rateText(speed?.down),
            ssd: Calculations.percentText(disk),
            cpu: Calculations.percentText(cpu),
            memory: Calculations.percentText(memory)
        )
    }

    @objc private func updateDisk() {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys)
        let total = values?.volumeTotalCapacity
        let available = values?.volumeAvailableCapacityForImportantUsage
        diskMenu.show(total: total, available: available)
        disk = total.flatMap { total in available.flatMap { Calculations.diskUsedPercent(total: total, available: $0) } }
    }

    private func cpuUsed() -> Int? {
        guard let ticks = CPU.ticks(host: host) else { return nil }
        defer { previousTicks = ticks }
        guard let previousTicks else { return nil }
        return Calculations.cpuUsedPercent(ticks: ticks, previous: previousTicks, idle: Int(CPU_STATE_IDLE))
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
