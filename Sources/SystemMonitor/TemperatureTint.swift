import AppKit

struct TemperatureTint: Hashable {
    private let degrees: Int

    init?(celsius: Double?) {
        guard let celsius, celsius.isFinite else { return nil }
        degrees = Int(min(90, max(45, celsius)).rounded())
    }

    var color: NSColor {
        let hue: Double
        switch degrees {
        case ...60: hue = 140 + (52 - 140) * Double(degrees - 45) / 15
        case ...80: hue = 52 + (28 - 52) * Double(degrees - 60) / 20
        default:    hue = 28 + (2 - 28) * Double(degrees - 80) / 10
        }
        return NSColor(hue: hue / 360, saturation: 0.92, brightness: 0.98, alpha: 1)
    }
}
