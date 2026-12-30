import AppKit

@MainActor final class DiskMenu {
    let menu = NSMenu()
    private let available = InfoRow("Available", indented: true)
    private let used = InfoRow("Used", indented: true)
    private let total = InfoRow("Total", indented: true)

    init() {
        menu.addItem(available.menuItem())
        menu.addItem(used.menuItem())
        menu.addItem(total.menuItem())
        menu.addItem(.separator())
        menu.addItem(ActivityMonitor.menuItem())
    }

    func show(total: Int?, available: Int64?) {
        let used = total.flatMap { total in available.map { Int64(total) - $0 } }
        self.available.show("Available", Calculations.storageText(available))
        self.used.show("Used", Calculations.storageText(used))
        self.total.show("Total", Calculations.storageText(total.map { Int64($0) }))
    }
}
