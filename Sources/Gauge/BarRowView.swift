import CodexBarCore
import SwiftUI

/// Renders a single ``GaugeBar`` as a labelled progress row.
///
/// Layout mirrors the Gauge card screenshot: a bold title, a thin filled
/// progress track, then a two-column footer:
///   - leading: "77% left" (or "77% used") with an optional "41% in reserve" line
///   - trailing: "Resets in 1h 48m" with an optional pace verdict
///     ("Lasts until reset" or "Runs out in 16d 4h").
///
/// All numeric/relative strings are formatted via ``UsageFormatter`` so the row
/// stays consistent with the rest of the app.
struct GaugeBarRow: View {
    /// The bar to render. All displayed values are derived from this model.
    let bar: GaugeBar
    /// When `true`, the leading percent reads "X% used"; otherwise "X% left".
    let showUsed: Bool
    /// Reference time for countdown/relative formatting (injected for testability).
    let now: Date

    init(bar: GaugeBar, showUsed: Bool = false, now: Date = .init()) {
        self.bar = bar
        self.showUsed = showUsed
        self.now = now
    }

    /// Claude brand tint used for the progress fill, matching the app's Claude orange.
    private static let tint = Color(red: 0.94, green: 0.53, blue: 0.18)

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(self.bar.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            GaugeBarTrack(fillPercent: self.fillPercent, tint: Self.tint)
                .frame(height: 6)

            self.footer
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Two-column footer beneath the track.
    private var footer: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(self.percentLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let reserve = self.reserveLine {
                    Text(reserve)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 1) {
                if let reset = self.resetLine {
                    Text(reset)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let pace = self.paceLine {
                    Text(pace)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: - Derived strings

    /// Percent the track fills, `0...100`. Mirrors the leading label: by default the bar shows what's
    /// *remaining* (a depleting fuel gauge that drains left-to-right as usage grows), inverting to the
    /// *used* portion when `showUsed` is on.
    private var fillPercent: Double {
        let used = min(100, max(0, self.bar.usedPercent))
        return self.showUsed ? used : 100 - used
    }

    /// "77% left" / "77% used", clamped to 0...100.
    private var percentLine: String {
        let used = min(100, max(0, self.bar.usedPercent))
        return UsageFormatter.usageLine(remaining: 100 - used, used: used, showUsed: self.showUsed)
    }

    /// "41% in reserve", or `nil` when the bar carries no reserve.
    private var reserveLine: String? {
        guard let reserve = self.bar.reservePercent else { return nil }
        let value = Int(reserve.rounded())
        guard value > 0 else { return nil }
        return "\(value)% in reserve"
    }

    /// "Resets in 1h 48m" / "Resets tomorrow, 9:00 AM", or `nil` when no reset is known.
    private var resetLine: String? {
        if let resetsAt = self.bar.resetsAt {
            let countdown = UsageFormatter.resetCountdownDescription(from: resetsAt, now: self.now)
            return countdown == "now" ? "Resets now" : "Resets \(countdown)"
        }
        guard let desc = self.bar.resetDescription?.trimmingCharacters(in: .whitespacesAndNewlines),
              !desc.isEmpty
        else { return nil }
        return desc
    }

    /// Pace verdict: "Lasts until reset", "Runs out in 16d 4h", or `nil` when no pace is available.
    private var paceLine: String? {
        switch self.bar.lastsUntilReset {
        case .some(true):
            return "Lasts until reset"
        case .some(false):
            guard let runsOutAt = self.bar.runsOutAt else { return nil }
            let countdown = UsageFormatter.resetCountdownDescription(from: runsOutAt, now: self.now)
            return countdown == "now" ? "Runs out now" : "Runs out \(countdown)"
        case .none:
            return nil
        }
    }
}

/// A thin, rounded usage track that fills left-to-right by `fillPercent` (0...100).
private struct GaugeBarTrack: View {
    let fillPercent: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            let fraction = CGFloat(min(100, max(0, self.fillPercent)) / 100)
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(self.tint.opacity(0.18))
                Capsule(style: .continuous)
                    .fill(self.tint)
                    .frame(width: max(0, proxy.size.width * fraction))
            }
        }
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Gauge bars") {
    VStack(alignment: .leading, spacing: 14) {
        GaugeBarRow(
            bar: GaugeBar(
                id: "session",
                title: "Session",
                usedPercent: 23,
                resetsAt: Date().addingTimeInterval(108 * 60),
                resetDescription: nil,
                reservePercent: 41,
                lastsUntilReset: true,
                runsOutAt: nil,
                kind: .usage))
        GaugeBarRow(
            bar: GaugeBar(
                id: "weekly",
                title: "Weekly",
                usedPercent: 68,
                resetsAt: Date().addingTimeInterval(16 * 24 * 3600 + 4 * 3600),
                resetDescription: nil,
                reservePercent: nil,
                lastsUntilReset: false,
                runsOutAt: Date().addingTimeInterval(16 * 24 * 3600 + 4 * 3600),
                kind: .usage),
            showUsed: true)
        GaugeBarRow(
            bar: GaugeBar(
                id: "reserve",
                title: "Extra usage",
                usedPercent: 5,
                resetsAt: nil,
                resetDescription: "Resets at billing cycle",
                reservePercent: nil,
                lastsUntilReset: nil,
                runsOutAt: nil,
                kind: .extraUsage))
    }
    .padding()
    .frame(width: 320)
}
#endif
