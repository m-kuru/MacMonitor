import Foundation

enum AlertSettings {
    static let notificationsKey = "temperatureNotificationsEnabled"
    static let thresholdKey = "temperatureAlertThreshold"
    static let thresholdChoices = [60, 65, 70, 75, 80, 85, 90]
    static let defaultThreshold = Int(HeatMonitor.defaultThreshold)

    static var notificationsEnabled: Bool {
        UserDefaults.standard.object(forKey: notificationsKey) as? Bool ?? true
    }

    static var threshold: Int {
        let stored = UserDefaults.standard.object(forKey: thresholdKey) as? Int
        return stored.flatMap { thresholdChoices.contains($0) ? $0 : nil } ?? defaultThreshold
    }
}
