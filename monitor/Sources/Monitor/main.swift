import AppKit
import ServiceManagement

private struct Counters {
    let received: UInt32
    let sent: UInt32
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let host = mach_host_self()
    private lazy var networkMenu = NetworkMenu()
    private lazy var diskMenu = DiskMenu()
    private lazy var cpuMenu = CPUMenu(host: host)
    private lazy var memoryMenu = MemoryMenu(host: host)
    private var previousTicks: [natural_t]?
    private var previousCounters: [String: Counters] = [:]
    private var previousTime: TimeInterval?
    private var disk: Int?
    private var timers: [Timer] = []
    private var displayAsleep = false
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

    @objc private func visibilityChanged() {
        if displayAsleep || item.button?.window?.screen == nil {
            timers.forEach { $0.invalidate() }
            timers = []
            previousTicks = nil
            networkMenu.clearHistory()
            cpuMenu.clearHistory()
            memoryMenu.clearHistory()
            previousCounters = [:]
            previousTime = nil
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
        let speed = networkSpeed()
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

    private func interfaceCounters() -> [String: Counters]? {
        let ethernet: UInt8 = 6
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }

        var counters: [String: Counters] = [:]
        var cursor = list
        while let entry = cursor?.pointee {
            cursor = entry.ifa_next
            guard entry.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                  let data = entry.ifa_data?.assumingMemoryBound(to: if_data.self).pointee,
                  data.ifi_type == ethernet
            else { continue }
            counters[String(cString: entry.ifa_name)] = Counters(received: data.ifi_ibytes, sent: data.ifi_obytes)
        }
        return counters
    }

    private func networkSpeed() -> (up: Double, down: Double)? {
        guard let counters = interfaceCounters() else { return nil }
        let time = ProcessInfo.processInfo.systemUptime
        defer {
            previousCounters = counters
            previousTime = time
        }
        guard let previousTime, time > previousTime else { return nil }

        var up = 0.0
        var down = 0.0
        for (name, new) in counters {
            guard let old = previousCounters[name] else { continue }
            up += Calculations.counterIncrease(new.sent, old.sent)
            down += Calculations.counterIncrease(new.received, old.received)
        }
        return (up / (time - previousTime), down / (time - previousTime))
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
