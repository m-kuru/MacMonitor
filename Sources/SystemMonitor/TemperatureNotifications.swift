import Foundation
import OSLog
import UserNotifications

@MainActor
final class TemperatureNotifications: NSObject, UNUserNotificationCenterDelegate {
    private enum Authorization {
        case notRequested
        case requesting
        case finished
        case unavailable
    }

    private struct Warning {
        let requestedLevel: HeatLevel
        let measuredLevel: HeatLevel
        let celsius: Double
    }

    private var center: UNUserNotificationCenter?
    private var authorization = Authorization.notRequested
    private var pending: Warning?

    func start() {
        guard authorization == .notRequested else { return }
        guard Bundle.main.bundleURL.pathExtension == "app", Bundle.main.bundleIdentifier != nil else {
            authorization = .unavailable
            pending = nil
            return
        }

        let center = UNUserNotificationCenter.current()
        self.center = center
        authorization = .requesting
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { @Sendable [weak self] granted, error in
            Self.log(error, operation: "request temperature notification permission")
            Task { @MainActor [weak self] in
                self?.finishAuthorization(granted: granted)
            }
        }
    }

    func update(level: HeatLevel?, celsius: Double?, alert: HeatLevel?) {
        guard let level, level != .normal, let celsius, celsius.isFinite else {
            pending = nil
            return
        }

        let hasHotWarning = alert == .hot || pending?.requestedLevel == .hot
        let hasVeryHotWarning = alert == .veryHot || pending?.requestedLevel == .veryHot
        guard hasHotWarning || hasVeryHotWarning else { return }

        let warning = Warning(
            requestedLevel: hasVeryHotWarning ? .veryHot : .hot,
            measuredLevel: level,
            celsius: celsius
        )

        switch authorization {
        case .notRequested, .requesting:
            pending = warning
            start()
        case .finished:
            deliver(warning)
        case .unavailable:
            return
        }
    }

    private func finishAuthorization(granted: Bool) {
        authorization = .finished
        let warning = pending
        pending = nil
        if granted, let warning {
            deliver(warning)
        }
    }

    private func deliver(_ warning: Warning) {
        guard let center else { return }

        let temperature = warning.celsius.formatted(
            .number.precision(.fractionLength(1)).locale(Locale(identifier: "tr_TR"))
        )
        let content = UNMutableNotificationContent()
        content.title = warning.requestedLevel == .veryHot && warning.measuredLevel == .veryHot
            ? "CPU sıcaklığı çok yüksek"
            : "CPU sıcaklığı yüksek"
        content.body = "CPU sıcaklığı şu anda \(temperature) °C."
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: UUID().uuidString, content: content, trigger: nil
        )
        center.add(request) { @Sendable error in
            Self.log(error, operation: "post a temperature notification")
        }
    }

    private nonisolated static func log(_ error: Error?, operation: String) {
        guard let error = error as NSError?,
              error.domain != UNErrorDomain || error.code != UNError.Code.notificationsNotAllowed.rawValue else {
            return
        }
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "SystemMonitor", category: "notifications")
            .error("Could not \(operation, privacy: .public). \(error.domain, privacy: .public) (\(error.code))")
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
