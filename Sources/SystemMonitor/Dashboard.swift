import AppKit
import Darwin
import SwiftUI

@MainActor
struct Dashboard: View {
    @ObservedObject var store: MonitorStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    private static let turkish = Locale(identifier: "tr_TR")
    private static let historyDuration: TimeInterval = 60
    private static let cardRadius: CGFloat = 14
    private static let processorName: String? = {
        let key = "machdep.cpu.brand_string"
        var size = 0
        guard sysctlbyname(key, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        let result = bytes.withUnsafeMutableBytes { sysctlbyname(key, $0.baseAddress, &size, nil, 0) }
        guard result == 0 else { return nil }
        let name = String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let sample = store.sample

            GlassGroup {
                VStack(spacing: 7) {
                    header(temperature: sample?.temperatureC)
                    processor(sample, now: timeline.date)
                    applications(sample)
                    card {
                        VStack(spacing: 7) {
                    splitRow {
                        temperatureView(sample)
                    } trailing: {
                        thermalView(sample)
                    }
                    rowSeparator
                    splitRow {
                        capacity(
                            "Bellek",
                            icon: "memorychip",
                            used: sample?.memoryUsedBytes,
                            total: sample?.memoryTotalBytes,
                            color: purple,
                            divisor: 1_073_741_824,
                            unit: "GiB"
                        )
                    } trailing: {
                        capacity(
                            "Disk",
                            icon: "internaldrive",
                            used: sample?.diskUsedBytes,
                            total: sample?.diskTotalBytes,
                            color: teal,
                            divisor: 1_000_000_000,
                            unit: "GB",
                            digits: 0
                        )
                        .help("Başlangıç diskinin kullanılan alanı ve toplam kapasitesi.")
                    }
                    rowSeparator
                    splitRow {
                        networkRate("İndirme", icon: "arrow.down", bps: sample?.downloadBps, color: blue)
                    } trailing: {
                        networkRate("Yükleme", icon: "arrow.up", bps: sample?.uploadBps, color: purple)
                    }
                        }
                    }
                    footer(sample)
                }
            }
            .padding(10)
        }
        .frame(width: 340)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Palette

    private var blue: Color {
        colorScheme == .dark
            ? Color(red: 0.46, green: 0.72, blue: 1)
            : Color(red: 0.10, green: 0.35, blue: 0.72)
    }

    private var teal: Color {
        colorScheme == .dark
            ? Color(red: 0.37, green: 0.80, blue: 0.74)
            : Color(red: 0.03, green: 0.43, blue: 0.40)
    }

    private var purple: Color {
        colorScheme == .dark
            ? Color(red: 0.74, green: 0.64, blue: 1)
            : Color(red: 0.40, green: 0.30, blue: 0.70)
    }

    private var amber: Color {
        colorScheme == .dark
            ? Color(red: 1, green: 0.74, blue: 0.38)
            : Color(red: 0.56, green: 0.32, blue: 0.05)
    }

    // MARK: Layout helpers

    private func card<Content: View>(tint: Color? = nil, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassBackground(
                RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous),
                tint: tint?.opacity(0.12)
            )
    }

    private func splitRow<Leading: View, Trailing: View>(
        @ViewBuilder _ leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 10) {
            leading().frame(maxWidth: .infinity, alignment: .leading)
            columnSeparator
            trailing().frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var rowSeparator: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.10))
            .frame(height: 1 / displayScale)
            .accessibilityHidden(true)
    }

    private var columnSeparator: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(width: 1 / displayScale)
            .frame(maxHeight: .infinity)
            .accessibilityHidden(true)
    }

    private func heading(_ title: String, icon: String, color: Color) -> some View {
        Label {
            Text(title)
                .foregroundStyle(.secondary)
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(color)
                .frame(width: 13)
                .accessibilityHidden(true)
        }
        .font(.system(size: 11, weight: .semibold))
        .labelStyle(TightLabelStyle())
    }

    private func meter(_ fraction: Double?, color: Color, height: CGFloat) -> some View {
        Capsule()
            .fill(Color.primary.opacity(0.09))
            .overlay(alignment: .leading) {
                GeometryReader { geometry in
                    if let fraction {
                        Capsule()
                            .fill(LinearGradient(
                                colors: [color.opacity(0.65), color],
                                startPoint: .leading,
                                endPoint: .trailing
                            ))
                            .frame(width: max(height, geometry.size.width * min(1, max(0, fraction))))
                    }
                }
            }
            .frame(height: height)
            .accessibilityHidden(true)
    }

    // MARK: Sections

    private func header(temperature: Double?) -> some View {
        let tint = TemperatureTint(celsius: temperature).map { Color(nsColor: $0.color) } ?? .secondary
        return HStack(spacing: 8) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .glassBackground(Circle(), tint: tint.opacity(0.18))
                .accessibilityHidden(true)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Sistem Monitörü")
                    .font(.system(size: 14, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                    .fixedSize()
                if let processorName = Self.processorName {
                    Text(processorName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(processorName)
                }
            }

            Spacer(minLength: 4)

            SettingsButton()
        }
        .padding(.horizontal, 2)
    }

    private func processor(_ sample: MonitorSample?, now: Date) -> some View {
        let end = sample.map { max(now, $0.timestamp) } ?? now
        let currentUsage = cpuUsage(sample?.cpuPercent)

        return card(tint: blue) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    heading("İşlemci", icon: "cpu", color: blue)
                    Spacer()
                    Text(currentUsage)
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("İşlemci kullanımı")
                .accessibilityValue(currentUsage)

                ProcessorChart(
                    history: store.history,
                    end: end,
                    duration: Self.historyDuration,
                    color: blue
                )
            }
        }
    }

    private func applications(_ sample: MonitorSample?) -> some View {
        let usage = sample?.appUsage
        let cpuApps = usage.flatMap { $0.hasCPUBaseline ? $0.cpu : nil }
        let cpuCapacity = 100 * Double(max(1, ProcessInfo.processInfo.activeProcessorCount))
        let memoryTotal = sample?.memoryTotalBytes.map { Double($0) }

        return card {
            HStack(alignment: .top, spacing: 10) {
                appRanking(
                    "En çok CPU",
                    icon: "cpu",
                    color: blue,
                    entries: cpuApps,
                    detail: "Bir işlemci çekirdeğinin tam kullanımı yüzde 100’dür. Bir uygulama birden fazla çekirdek kullanabilir.",
                    value: cpuUsage,
                    fraction: { $0 / cpuCapacity }
                )
                columnSeparator
                appRanking(
                    "En çok bellek",
                    icon: "memorychip",
                    color: purple,
                    entries: usage?.memory,
                    detail: "Uygulamalar fiziksel bellek kullanımına göre sıralanır.",
                    value: appMemory,
                    fraction: { bytes in memoryTotal.map { bytes / $0 } }
                )
            }
        }
    }

    private func appRanking(
        _ title: String,
        icon: String,
        color: Color,
        entries: [AppUsageEntry]?,
        detail: String,
        value: (Double) -> String,
        fraction: (Double) -> Double?
    ) -> some View {
        let rows = (entries ?? []).prefix(AppUsageSampler.rankLimit).map {
            (entry: $0, amount: value($0.value), fraction: fraction($0.value))
        }
        return VStack(alignment: .leading, spacing: 4) {
            heading(title, icon: icon, color: color)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHint(detail)
                .help(detail)

            VStack(alignment: .leading, spacing: 3) {
                if rows.isEmpty {
                    Text(entries == nil ? "Ölçüm bekleniyor" : "Uygulama verisi yok")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        appRow(row.entry, amount: row.amount, fraction: row.fraction, color: color)
                    }
                }
            }
            .frame(height: CGFloat(AppUsageSampler.rankLimit) * 20 + CGFloat(AppUsageSampler.rankLimit - 1) * 3,
                   alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private func appRow(_ entry: AppUsageEntry, amount: String, fraction: Double?, color: Color) -> some View {
        HStack(spacing: 6) {
            Image(nsImage: AppIconCache.icon(for: entry.bundlePath))
                .resizable()
                .interpolation(.high)
                .frame(width: 15, height: 15)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(entry.name)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(amount)
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .fixedSize()
                }
                meter(fraction, color: color, height: 2)
            }
        }
        .frame(height: 20)
        .accessibilityElement(children: .combine)
        .help("\(entry.name) · \(amount)")
    }

    private func temperatureView(_ sample: MonitorSample?) -> some View {
        let celsius = sample?.temperatureC
        let temperature = celsius.map { "\(decimal($0, digits: 1)) °C" }
        let tint = TemperatureTint(celsius: celsius).map { Color(nsColor: $0.color) }

        return HStack(spacing: 5) {
            heading("Sıcaklık", icon: "thermometer.medium", color: amber)
            Spacer(minLength: 0)
            Text(temperature ?? (sample == nil ? "—" : "Veri yok"))
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(tint ?? .secondary)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .help("İşlemci sensörlerinde okunan en yüksek sıcaklık.")
    }

    private func thermalView(_ sample: MonitorSample?) -> some View {
        let thermal = sample.map { thermalStatus($0.thermalState) }
        return HStack(spacing: 5) {
            heading("Termal", icon: "gauge.with.dots.needle.50percent", color: teal)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                if let thermal {
                    Circle()
                        .fill(thermal.color)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                }
                Text(thermal?.title ?? "—")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(thermal == nil ? .secondary : .primary)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func capacity(
        _ title: String,
        icon: String,
        used: UInt64?,
        total: UInt64?,
        color: Color,
        divisor: Double,
        unit: String,
        digits: Int = 1
    ) -> some View {
        let usedLabel = used.map { decimal(Double($0) / divisor, digits: digits) } ?? "—"
        let totalLabel = total.map { "\(decimal(Double($0) / divisor, digits: digits)) \(unit)" } ?? "—"

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                heading(title, icon: icon, color: color)
                Spacer(minLength: 0)
                Text("\(usedLabel) / \(totalLabel)")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
            }
            .lineLimit(1)

            meter(usageFraction(used: used, total: total), color: color, height: 3)
        }
        .accessibilityElement(children: .combine)
    }

    private func networkRate(_ title: String, icon: String, bps: Double?, color: Color) -> some View {
        HStack(spacing: 5) {
            heading(title, icon: icon, color: color)
            Spacer(minLength: 0)
            Text(rate(bps))
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ağ · \(title)")
        .accessibilityValue(rate(bps))
    }

    private func footer(_ sample: MonitorSample?) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "clock")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(sample.map { uptime($0.uptime) } ?? "—")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
            }
            .lineLimit(1)
            .help("Açık kalma süresi")
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Açık kalma süresi")

            Spacer(minLength: 4)

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("Çıkış", systemImage: "power")
                    .labelStyle(TightLabelStyle())
                    .font(.system(size: 11, weight: .semibold))
            }
            .glassButtonStyle()
            .controlSize(.small)
            .noFocusEffect()
            .keyboardShortcut("q", modifiers: .command)
            .help("Sistem Monitörü’nden çık")
        }
        .padding(.horizontal, 4)
    }

    // MARK: Formatting

    private func thermalStatus(_ state: ProcessInfo.ThermalState) -> (title: String, color: Color) {
        switch state {
        case .nominal: ("Normal", teal)
        case .fair: ("Yükselmiş", amber)
        case .serious: ("Yüksek", .orange)
        case .critical: ("Kritik", .red)
        @unknown default: ("Bilinmiyor", .secondary)
        }
    }

    private func usageFraction(used: UInt64?, total: UInt64?) -> Double? {
        guard let used, let total, total > 0 else { return nil }
        return min(1, Double(used) / Double(total))
    }

    private func decimal(_ value: Double, digits: Int) -> String {
        value.formatted(
            .number.locale(Self.turkish).precision(.fractionLength(0...digits))
        )
    }

    private func cpuUsage(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        return "%\(decimal(value, digits: 1))"
    }

    private func appMemory(_ bytes: Double) -> String {
        guard bytes.isFinite, bytes >= 0 else { return "—" }
        let mebibytes = bytes / 1_048_576
        if mebibytes >= 1_024 {
            return "\(decimal(mebibytes / 1_024, digits: 1)) GiB"
        }
        return "\(decimal(mebibytes, digits: 1)) MiB"
    }

    private func rate(_ bytesPerSecond: Double?) -> String {
        guard let bytesPerSecond, bytesPerSecond.isFinite, bytesPerSecond >= 0 else { return "—" }
        let units = ["B/sn", "KB/sn", "MB/sn", "GB/sn", "TB/sn"]
        var scaled = bytesPerSecond
        var unit = 0
        while scaled >= 1_000, unit < units.count - 1 {
            scaled /= 1_000
            unit += 1
        }
        return "\(decimal(scaled, digits: unit == 0 ? 0 : 1)) \(units[unit])"
    }

    private func uptime(_ interval: TimeInterval) -> String {
        let seconds = Int(max(0, interval))
        let days = seconds / 86_400
        let hours = (seconds / 3_600) % 24
        let minutes = (seconds / 60) % 60

        if days > 0 { return "\(days) gün \(hours) sa \(minutes) dk" }
        if hours > 0 { return "\(hours) sa \(minutes) dk" }
        if minutes > 0 { return "\(minutes) dk" }
        return "\(seconds) sn"
    }
}

@MainActor
private enum AppIconCache {
    private static var icons: [String: NSImage] = [:]

    static func icon(for bundlePath: String) -> NSImage {
        if let icon = icons[bundlePath] { return icon }
        if icons.count >= 64 { icons.removeAll() }
        let icon = NSWorkspace.shared.icon(forFile: bundlePath)
        icons[bundlePath] = icon
        return icon
    }
}

private struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
            configuration.title
        }
    }
}

private struct ProcessorChart: View {
    let history: [MonitorSample]
    let end: Date
    let duration: TimeInterval
    let color: Color
    private let plotHeight: CGFloat = 50
    private let verticalInset: CGFloat = 6

    var body: some View {
        let start = end.addingTimeInterval(-duration)
        let visibleHistory = history.filter { $0.timestamp >= start && $0.timestamp <= end }
        let hasSamples = visibleHistory.contains { $0.cpuPercent?.isFinite == true }

        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 7) {
                Canvas { context, size in
                    drawGrid(context, size: size)
                    for series in points(in: visibleHistory, from: start, size: size) {
                        drawSeries(series, in: context, size: size)
                    }
                }
                .frame(height: plotHeight)
                .overlay {
                    if !hasSamples {
                        Text("Ölçüm bekleniyor")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .trailing) {
                    Text("%100")
                    Spacer()
                    Text("%50")
                    Spacer()
                    Text("%0")
                }
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(width: 32, height: plotHeight, alignment: .trailing)
            }

            HStack {
                Text("−60 sn")
                Spacer()
                Text("Şimdi")
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.trailing, 39)
        }
        .help("Son 60 saniyenin işlemci kullanımı.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Son 60 saniyenin işlemci kullanımı")
        .accessibilityValue(hasSamples ? historySummary(visibleHistory) : "Ölçüm bekleniyor")
    }

    private func drawGrid(_ context: GraphicsContext, size: CGSize) {
        var grid = Path()
        for fraction in [0.0, 0.5, 1.0] {
            let y = verticalInset + (size.height - 2 * verticalInset) * fraction
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: size.width, y: y))
        }
        for fraction in [0.25, 0.5, 0.75] {
            let x = size.width * fraction
            grid.move(to: CGPoint(x: x, y: verticalInset))
            grid.addLine(to: CGPoint(x: x, y: size.height - verticalInset))
        }
        context.stroke(grid, with: .color(Color.primary.opacity(0.13)), lineWidth: 0.7)
    }

    private func points(in samples: [MonitorSample], from start: Date, size: CGSize) -> [[CGPoint]] {
        let pointInset: CGFloat = 2.5
        var segments: [[CGPoint]] = []
        var segment: [CGPoint] = []
        var lastTimestamp: Date?

        for sample in samples {
            let hasGap = lastTimestamp.map { sample.timestamp.timeIntervalSince($0) > 3 } ?? false
            let usage = sample.cpuPercent

            if (hasGap || usage?.isFinite != true), !segment.isEmpty {
                segments.append(segment)
                segment.removeAll(keepingCapacity: true)
            }
            lastTimestamp = sample.timestamp
            guard let usage, usage.isFinite else { continue }

            let elapsed = sample.timestamp.timeIntervalSince(start)
            let fraction = min(100, max(0, usage)) / 100
            segment.append(
                CGPoint(
                    x: pointInset + (size.width - pointInset * 2) * elapsed / duration,
                    y: verticalInset + (size.height - verticalInset * 2) * (1 - fraction)
                )
            )
        }

        if !segment.isEmpty { segments.append(segment) }
        return segments
    }

    private func drawSeries(_ points: [CGPoint], in context: GraphicsContext, size: CGSize) {
        guard let first = points.first, let last = points.last else { return }
        let bottom = size.height - verticalInset

        if points.count > 1 {
            var line = Path()
            line.addLines(points)

            var area = line
            area.addLine(to: CGPoint(x: last.x, y: bottom))
            area.addLine(to: CGPoint(x: first.x, y: bottom))
            area.closeSubpath()

            context.fill(
                area,
                with: .linearGradient(
                    Gradient(colors: [color.opacity(0.30), color.opacity(0.05)]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: 0, y: bottom)
                )
            )
            context.stroke(line, with: .color(color), style: StrokeStyle(
                lineWidth: 1.65,
                lineCap: .round,
                lineJoin: .round
            ))
        }

        let dot = CGRect(x: last.x - 2.3, y: last.y - 2.3, width: 4.6, height: 4.6)
        context.fill(Path(ellipseIn: dot), with: .color(color))
    }

    private func historySummary(_ samples: [MonitorSample]) -> String {
        let values = samples.compactMap(\.cpuPercent).filter(\.isFinite)
        guard let minimum = values.min(), let maximum = values.max() else {
            return "Ölçüm bekleniyor"
        }
        let style = FloatingPointFormatStyle<Double>.number
            .locale(Locale(identifier: "tr_TR"))
            .precision(.fractionLength(0...1))
        return "En düşük %\(minimum.formatted(style)), en yüksek %\(maximum.formatted(style))"
    }
}
