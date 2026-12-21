enum HeatLevel: Int, Sendable {
    case normal
    case hot
    case veryHot
}

struct HeatMonitor {
    // Warn at the threshold and again 10 °C above it.
    // Alerts reset after 30 s below threshold - 3.
    static let defaultThreshold = 80.0

    private var highestAlert = HeatLevel.normal
    private var cooling: (since: ContinuousClock.Instant, last: ContinuousClock.Instant)?

    mutating func observe(
        _ celsius: Double?,
        threshold: Double = defaultThreshold,
        at now: ContinuousClock.Instant
    ) -> (level: HeatLevel?, alert: HeatLevel?) {
        guard let celsius, celsius.isFinite else {
            cooling = nil
            return (nil, nil)
        }

        if celsius < threshold - 3 {
            if let cooling, (Duration.zero ... .seconds(3)).contains(cooling.last.duration(to: now)) {
                self.cooling?.last = now
                if cooling.since.duration(to: now) >= .seconds(30) {
                    highestAlert = .normal
                }
            } else {
                cooling = (since: now, last: now)
            }
        } else {
            cooling = nil
        }

        let level: HeatLevel
        switch celsius {
        case (threshold + 10)...: level = .veryHot
        case threshold...: level = .hot
        default: level = .normal
        }

        guard level.rawValue > highestAlert.rawValue else { return (level, nil) }
        highestAlert = level
        return (level, level)
    }
}
