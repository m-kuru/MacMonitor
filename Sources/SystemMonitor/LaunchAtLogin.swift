import Foundation
import OSLog
import ServiceManagement

@MainActor
final class LaunchAtLogin: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var needsApproval = false

    let isAvailable = Bundle.main.bundleURL.pathExtension == "app"

    init() {
        refresh()
    }

    func refresh() {
        guard isAvailable else { return }
        let status = SMAppService.mainApp.status
        isEnabled = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
    }

    func setEnabled(_ enabled: Bool) {
        guard isAvailable else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "SystemMonitor", category: "login-item")
                .error("Could not change the login item. \(error.localizedDescription, privacy: .public)")
        }
        refresh()
        if needsApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}
