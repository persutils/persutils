import AppKit

@MainActor final class Preview: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let view = NSScrollView(frame: NSRect(x: 0, y: 0, width: 680, height: 260))
    private let rows: [Tidy.Row]

    init(_ rows: [Tidy.Row]) {
        self.rows = rows
        super.init()
        let table = NSTableView(frame: view.bounds)
        table.style = .fullWidth
        table.rowHeight = 24
        table.usesAlternatingRowBackgroundColors = true
        table.selectionHighlightStyle = .none
        for title in ["Before", "After"] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(title))
            column.title = title
            column.width = 320
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        view.documentView = table
        view.hasVerticalScroller = true
        view.borderType = .lineBorder
        table.sizeToFit()
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn else { return nil }
        let reused = tableView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? NSTableCellView
        let cell = reused ?? makeCell(for: tableColumn, height: tableView.rowHeight)
        let isAfter = tableColumn.title == "After"
        cell.textField?.stringValue = isAfter ? rows[row].after : rows[row].before
        cell.textField?.textColor = isAfter && rows[row].isStaying ? .secondaryLabelColor : .labelColor
        return cell
    }

    private func makeCell(for column: NSTableColumn, height: CGFloat) -> NSTableCellView {
        let label = NSTextField(labelWithString: column.title)
        label.lineBreakMode = .byTruncatingMiddle
        label.allowsExpansionToolTips = true
        let textHeight = label.fittingSize.height
        label.frame = NSRect(x: 0, y: (height - textHeight) / 2, width: column.width, height: textHeight)
        label.autoresizingMask = .width
        let cell = NSTableCellView(frame: NSRect(x: 0, y: 0, width: column.width, height: height))
        cell.identifier = column.identifier
        cell.textField = label
        cell.addSubview(label)
        return cell
    }
}

extension Tidy {
    @MainActor func isConfirmed() async -> Bool {
        await withCheckedContinuation { continuation in
            RunLoop.main.perform(inModes: [.common]) {
                continuation.resume(returning: MainActor.assumeIsolated { ask() })
            }
        }
    }

    @MainActor private func ask() -> Bool {
        let alert = NSAlert()
        alert.messageText = question
        alert.informativeText = details
        if !episodes.isEmpty {
            alert.addButton(withTitle: "Tidy")
            alert.addButton(withTitle: "Cancel")
        }
        let preview = Preview(rows)
        if !rows.isEmpty { alert.accessoryView = preview.view }
        NSApp.activate()
        let answer = withExtendedLifetime(preview) { alert.runModal() }
        return !episodes.isEmpty && answer == .alertFirstButtonReturn
    }
}
