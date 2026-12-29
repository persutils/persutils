import AppKit

@MainActor final class DiskMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu()
    private lazy var available = InfoRow("Available", indented: true)
    private lazy var used = InfoRow("Used", indented: true)
    private lazy var total = InfoRow("Total", indented: true)

    override init() {
        super.init()
        menu.addItem(available.menuItem())
        menu.addItem(used.menuItem())
        menu.addItem(total.menuItem())
        menu.addItem(.separator())
        menu.addItem(ActivityMonitor.menuItem())
        menu.delegate = self
    }

    func show(total: Int?, available: Int64?) {
        let used = total.flatMap { total in available.map { Int64(total) - $0 } }
        self.available.show("Available", Calculations.storageText(available))
        self.used.show("Used", Calculations.storageText(used))
        self.total.show("Total", Calculations.storageText(total.map { Int64($0) }))
    }
}
