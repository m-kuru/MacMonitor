import AppKit
import Combine

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor = MonitorStore()
    private let notifications = TemperatureNotifications()
    private var heat = HeatMonitor()
    private var panel: StatusPanel?
    private var samples: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = StatusPanel(store: monitor)
        if AlertSettings.notificationsEnabled {
            notifications.start()
        }
        samples = monitor.$history.sink { [weak self] history in
            self?.updateTemperature(history.last?.temperatureC)
        }
        monitor.start()
    }

    private func updateTemperature(_ celsius: Double?) {
        let reading = heat.observe(celsius, threshold: Double(AlertSettings.threshold), at: .now)
        panel?.update(level: reading.level, temperature: celsius)
        if AlertSettings.notificationsEnabled {
            notifications.update(level: reading.level, celsius: celsius, alert: reading.alert)
        } else {
            notifications.update(level: nil, celsius: nil, alert: nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        samples?.cancel()
        monitor.stop()
    }
}

@main
enum SystemMonitorApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
