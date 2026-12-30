import AppKit

@MainActor final class DiskMenu {
    private let available = InfoRow("Available", indented: true)
    private let used = InfoRow("Used", indented: true)
    private let total = InfoRow("Total", indented: true)
    private(set) lazy var section = SectionView([[available, used, total]])

    func show(total: Int?, available: Int64?) {
        let used = total.flatMap { total in available.map { Int64(total) - $0 } }
        self.available.show("Available", Calculations.storageText(available))
        self.used.show("Used", Calculations.storageText(used))
        self.total.show("Total", Calculations.storageText(total.map { Int64($0) }))
    }
}
