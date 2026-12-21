import Testing
@testable import SystemMonitor

@Test func heatLevelsFollowTheCurrentReadingAndAlertOnEscalation() {
    var monitor = HeatMonitor()
    let start = ContinuousClock().now

    let normal = monitor.observe(80.0.nextDown, at: start)
    #expect(normal.level == .normal)
    #expect(normal.alert == nil)

    let hot = monitor.observe(80, at: start + .seconds(1))
    #expect(hot.level == .hot)
    #expect(hot.alert == .hot)

    let stillHot = monitor.observe(90.0.nextDown, at: start + .seconds(2))
    #expect(stillHot.level == .hot)
    #expect(stillHot.alert == nil)

    let veryHot = monitor.observe(90, at: start + .seconds(3))
    #expect(veryHot.level == .veryHot)
    #expect(veryHot.alert == .veryHot)

    let cooling = monitor.observe(79, at: start + .seconds(4))
    #expect(cooling.level == .normal)
    #expect(cooling.alert == nil)
    #expect(monitor.observe(91, at: start + .seconds(5)).alert == nil)
}

@Test func startingVeryHotAlertsAtTheHighestLevelOnly() {
    var monitor = HeatMonitor()
    let start = ContinuousClock().now

    #expect(monitor.observe(92, at: start).alert == .veryHot)
    let hot = monitor.observe(85, at: start + .seconds(1))
    #expect(hot.level == .hot)
    #expect(hot.alert == nil)
    #expect(monitor.observe(92, at: start + .seconds(2)).alert == nil)
}

@Test func alertsRearmAfterExactlyThirtySecondsOfCooling() {
    var monitor = HeatMonitor()
    let start = ContinuousClock().now

    #expect(monitor.observe(90, at: start).alert == .veryHot)
    for second in stride(from: 1, through: 28, by: 3) {
        #expect(monitor.observe(77.0.nextDown, at: start + .seconds(second)).alert == nil)
    }

    var beforeDeadline = monitor
    #expect(beforeDeadline.observe(76, at: start + .milliseconds(30_999)).alert == nil)
    #expect(beforeDeadline.observe(90, at: start + .milliseconds(30_999)).alert == nil)

    #expect(monitor.observe(76, at: start + .seconds(31)).alert == nil)
    #expect(monitor.observe(80, at: start + .seconds(32)).alert == .hot)
    #expect(monitor.observe(90, at: start + .seconds(33)).alert == .veryHot)
}

@Test(arguments: [nil as Double?, .nan, .infinity, -.infinity])
func invalidTemperatureIsUnknownAndInterruptsCooling(_ invalid: Double?) {
    var monitor = HeatMonitor()
    let start = ContinuousClock().now

    #expect(monitor.observe(80, at: start).alert == .hot)
    for second in stride(from: 1, through: 28, by: 3) {
        _ = monitor.observe(76, at: start + .seconds(second))
    }

    let unknown = monitor.observe(invalid, at: start + .seconds(29))
    #expect(unknown.level == nil)
    #expect(unknown.alert == nil)
    _ = monitor.observe(76, at: start + .seconds(31))
    #expect(monitor.observe(80, at: start + .seconds(32)).alert == nil)
}

@Test func coolingIsInterruptedAtSeventySevenDegrees() {
    var monitor = HeatMonitor()
    let start = ContinuousClock().now

    #expect(monitor.observe(80, at: start).alert == .hot)
    for second in stride(from: 1, through: 28, by: 3) {
        _ = monitor.observe(76, at: start + .seconds(second))
    }

    #expect(monitor.observe(77, at: start + .seconds(29)).level == .normal)
    _ = monitor.observe(76, at: start + .seconds(31))
    #expect(monitor.observe(80, at: start + .seconds(32)).alert == nil)
}

@Test func aGapOfOverThreeSecondsInterruptsCooling() {
    var monitor = HeatMonitor()
    let start = ContinuousClock().now

    #expect(monitor.observe(80, at: start).alert == .hot)
    for second in stride(from: 1, through: 28, by: 3) {
        _ = monitor.observe(76, at: start + .seconds(second))
    }

    _ = monitor.observe(76, at: start + .milliseconds(31_001))
    #expect(monitor.observe(80, at: start + .seconds(32)).alert == nil)
}

@Test func customThresholdMovesWarningVeryHotAndRearmLevels() {
    var monitor = HeatMonitor()
    let start = ContinuousClock().now

    #expect(monitor.observe(70.0.nextDown, threshold: 70, at: start).level == .normal)
    #expect(monitor.observe(70, threshold: 70, at: start + .seconds(1)).alert == .hot)
    #expect(monitor.observe(80, threshold: 70, at: start + .seconds(2)).alert == .veryHot)

    for second in stride(from: 3, through: 33, by: 3) {
        #expect(monitor.observe(67.0.nextDown, threshold: 70, at: start + .seconds(second)).alert == nil)
    }
    #expect(monitor.observe(70, threshold: 70, at: start + .seconds(34)).alert == .hot)
}
