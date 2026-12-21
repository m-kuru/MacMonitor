import AppKit
import SwiftUI

struct SettingsButton: View {
    @StateObject private var controller = SettingsMenuController()

    var body: some View {
        Button {
            controller.show()
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .bold))
                .frame(width: 24, height: 24)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background(MenuAnchor(controller: controller))
        .glassBackground(Circle())
        .help("Ayarlar")
        .accessibilityLabel("Ayarlar")
    }
}

// NSMenu instead of a SwiftUI Menu: the panel refreshes every second
// and a SwiftUI menu would close its submenu on every refresh.
@MainActor
final class SettingsMenuController: NSObject, ObservableObject {
    fileprivate weak var anchor: NSView?
    private let loginItem = LaunchAtLogin()

    func show() {
        guard let anchor else { return }
        loginItem.refresh()
        let below = NSPoint(x: 0, y: anchor.isFlipped ? anchor.bounds.maxY + 4 : -4)
        makeMenu().popUp(positioning: nil, at: below, in: anchor)
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        if loginItem.isAvailable {
            let login = item("Girişte aç", action: #selector(toggleLoginItem))
            login.state = loginItem.isEnabled ? .on : .off
            menu.addItem(login)
            if loginItem.needsApproval {
                menu.addItem(note("Sistem Ayarları › Genel › Giriş Öğeleri’nden izin verin"))
            }
            menu.addItem(.separator())
        }

        menu.addItem(header("Sıcaklık bildirimleri"))

        let notificationsOn = AlertSettings.notificationsEnabled
        let notifications = item("Bildirim gönder", action: #selector(toggleNotifications))
        notifications.state = notificationsOn ? .on : .off
        menu.addItem(notifications)

        let threshold = AlertSettings.threshold
        let choices = NSMenu()
        choices.autoenablesItems = false
        for degrees in AlertSettings.thresholdChoices {
            let choice = item("\(degrees) °C", action: #selector(chooseThreshold(_:)))
            choice.tag = degrees
            choice.state = degrees == threshold ? .on : .off
            choices.addItem(choice)
        }
        let limit = NSMenuItem(title: "Uyarı sınırı: \(threshold) °C", action: nil, keyEquivalent: "")
        limit.submenu = choices
        limit.isEnabled = notificationsOn
        menu.addItem(limit)

        menu.addItem(note("Kritik uyarı: \(threshold + 10) °C"))
        return menu
    }

    private func item(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func note(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func header(_ title: String) -> NSMenuItem {
        if #available(macOS 14, *) {
            return .sectionHeader(title: title)
        }
        return note(title)
    }

    @objc private func toggleLoginItem() {
        loginItem.setEnabled(!loginItem.isEnabled)
    }

    @objc private func toggleNotifications() {
        UserDefaults.standard.set(!AlertSettings.notificationsEnabled, forKey: AlertSettings.notificationsKey)
    }

    @objc private func chooseThreshold(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.tag, forKey: AlertSettings.thresholdKey)
    }
}

private struct MenuAnchor: NSViewRepresentable {
    let controller: SettingsMenuController

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        controller.anchor = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        controller.anchor = view
    }
}
