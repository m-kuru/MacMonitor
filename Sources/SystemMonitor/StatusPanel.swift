import AppKit
import SwiftUI

@MainActor
final class StatusPanel: NSObject, NSPopoverDelegate {
    private static let language = Locale(identifier: "tr_TR")
    private static let appName = "Sistem Monitörü"
    private static let pulseSymbol = "waveform.path.ecg"
    private static let iconSize = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()
    private lazy var pulse = Self.makeTemplatePulse()
    private var tintedPulses: [TemperatureTint: NSImage] = [:]
    private let store: MonitorStore

    init(store: MonitorStore) {
        self.store = store
        super.init()
        popover.behavior = .transient
        popover.delegate = self
        let dashboard = Dashboard(store: store)
            .environment(\.locale, Self.language)
            .onExitCommand { [weak popover] in popover?.performClose(nil) }
        let host = NSHostingController(rootView: dashboard)
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.contentSize = host.view.fittingSize

        statusItem.button?.imagePosition = .imageOnly
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover(_:))
        update(level: nil, temperature: nil)
    }

    func update(level: HeatLevel?, temperature: Double?) {
        guard let button = statusItem.button else { return }
        let description: String
        switch level {
        case .normal:
            description = "Normal"
        case .hot:
            description = "Yüksek"
        case .veryHot:
            description = "Çok yüksek"
        case nil:
            description = "Bilinmiyor"
        }
        let image = pulseImage(temperature: temperature)
        if button.image !== image {
            button.image = image
        }

        let label: String
        if let temperature, temperature.isFinite {
            let degrees = temperature.formatted(
                .number.locale(Self.language).precision(.fractionLength(0...1))
            )
            label = "\(Self.appName) · CPU sıcaklığı \(degrees) °C (\(description))"
        } else {
            label = "\(Self.appName) · CPU sıcaklığı ölçülemiyor"
        }
        if button.toolTip != label {
            button.toolTip = label
            button.setAccessibilityLabel(label)
        }
    }

    func popoverWillShow(_ notification: Notification) {
        store.setDashboardVisible(true)
    }

    func popoverDidClose(_ notification: Notification) {
        store.setDashboardVisible(false)
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        guard sender.window != nil else { return }
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        if let window = popover.contentViewController?.view.window {
            window.makeKey()
            // Avoid the focus ring on the first button.
            window.makeFirstResponder(nil)
        }
    }

    private func pulseImage(temperature: Double?) -> NSImage? {
        guard let tint = TemperatureTint(celsius: temperature) else { return pulse }
        if let cached = tintedPulses[tint] { return cached }
        guard let image = Self.makeColoredPulse(color: tint.color) else { return pulse }
        tintedPulses[tint] = image
        return image
    }

    private static func makeTemplatePulse() -> NSImage? {
        let image = NSImage(systemSymbolName: pulseSymbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(iconSize)
        image?.isTemplate = true
        return image
    }

    private static func makeColoredPulse(color: NSColor) -> NSImage? {
        let palette = NSImage.SymbolConfiguration(paletteColors: [color])
        guard let symbol = NSImage(systemSymbolName: pulseSymbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(iconSize.applying(palette)),
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }

        // Rasterize it so the menu bar doesn't recolor the icon.
        let image = NSImage(size: symbol.size)
        for scale in [1, 2] {
            let width = Int(ceil(symbol.size.width * CGFloat(scale)))
            let height = Int(ceil(symbol.size.height * CGFloat(scale)))
            guard let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { continue }
            context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            symbol.draw(in: NSRect(origin: .zero, size: symbol.size))
            NSGraphicsContext.restoreGraphicsState()

            guard let raster = context.makeImage() else { continue }
            let representation = NSBitmapImageRep(cgImage: raster)
            representation.size = symbol.size
            image.addRepresentation(representation)
        }
        image.isTemplate = false
        return image.representations.isEmpty ? nil : image
    }
}
