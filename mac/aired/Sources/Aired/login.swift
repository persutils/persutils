import AppKit
import ServiceManagement

@MainActor final class Login: NSObject {
    var item: NSMenuItem {
        let item = NSMenuItem(title: "Open at Login", action: #selector(toggle), keyEquivalent: "")
        item.target = self
        item.state = SMAppService.mainApp.status == .enabled ? .on : .off
        return item
    }

    @objc private func toggle() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            guard service.status == .requiresApproval else { return showAlert(error.localizedDescription) }
        }
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    private func showAlert(_ reason: String) {
        let alert = NSAlert()
        alert.messageText = "Open at Login Didn’t Change"
        alert.informativeText = reason
        NSApp.activate()
        alert.runModal()
    }
}
