import AppKit
import Testing
@testable import SystemMonitor

@Test func pulseGoesFromGreenThroughYellowAndOrangeToRed() throws {
    for (celsius, expectedHue) in [(45.0, 140.0), (60, 52), (80, 28), (90, 2)] {
        let tint = try #require(TemperatureTint(celsius: celsius))
        #expect(abs(tint.color.hueComponent * 360 - expectedHue) < 0.01)
    }

    let hues = (45...90).compactMap { TemperatureTint(celsius: Double($0))?.color.hueComponent }
    #expect(hues.count == 46)
    for (lower, higher) in zip(hues, hues.dropFirst()) {
        #expect(lower > higher)
    }
}

@Test func pulsePaletteHandlesMissingAndOutOfRangeReadings() {
    #expect(TemperatureTint(celsius: nil) == nil)
    #expect(TemperatureTint(celsius: .nan) == nil)
    #expect(TemperatureTint(celsius: .infinity) == nil)
    #expect(TemperatureTint(celsius: 20) == TemperatureTint(celsius: 45))
    #expect(TemperatureTint(celsius: 110) == TemperatureTint(celsius: 90))
}
