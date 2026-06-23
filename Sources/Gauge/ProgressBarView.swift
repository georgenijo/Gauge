import SwiftUI

/// A static, rounded-capsule progress bar matching the CodexBar menu-card look.
///
/// Purely presentational: it draws a track, a tinted fill (representing either the *used* or the
/// *remaining* portion depending on ``showUsed``), and an optional thin vertical tick marking the
/// "in reserve" boundary. It contains no business logic — callers compute `usedPercent`,
/// `reservePercent`, and the `tint` (e.g. orange/green) from ``GaugeBar``.
///
/// The whole bar is rendered in a single `Canvas` on purpose: a single Canvas uses Core Graphics
/// internally and avoids the SwiftUI compositing modifiers (`.compositingGroup`, `.blendMode`) that
/// trigger Metal/RenderBox shader compilation on macOS 26.x (the cause of CodexBar issue #805).
struct GaugeProgressBar: View {
    /// How much of the window has been consumed, `0...100`.
    let usedPercent: Double

    /// When `true` the fill represents the *used* portion; when `false` it represents the
    /// *remaining* portion (`100 - usedPercent`).
    let showUsed: Bool

    /// Optional "X% in reserve" boundary (from `RateWindow.nextRegenPercent`), drawn as a thin tick.
    /// `nil` hides the tick.
    let reservePercent: Double?

    /// Fill color, supplied by the caller (typically orange when high-usage, green otherwise).
    let tint: Color

    @Environment(\.displayScale) private var displayScale

    /// - Parameters:
    ///   - usedPercent: Consumed percentage, `0...100`.
    ///   - showUsed: Draw the used portion (`true`) or the remaining portion (`false`).
    ///   - reservePercent: Optional reserve boundary tick, `0...100`; `nil` to hide.
    ///   - tint: Fill color.
    init(usedPercent: Double, showUsed: Bool = true, reservePercent: Double? = nil, tint: Color) {
        self.usedPercent = usedPercent
        self.showUsed = showUsed
        self.reservePercent = reservePercent
        self.tint = tint
    }

    /// The percentage actually drawn as the tinted fill, clamped to `0...100`.
    private var fillPercent: Double {
        let used = Self.clamp(self.usedPercent)
        return self.showUsed ? used : (100 - used)
    }

    var body: some View {
        Canvas { context, size in
            let scale = max(self.displayScale, 1)
            let cornerRadius = size.height / 2
            let cornerSize = CGSize(width: cornerRadius, height: cornerRadius)
            let rect = CGRect(origin: .zero, size: size)

            // Clip everything to the capsule so the fill and tick keep rounded ends.
            context.clip(to: Path(roundedRect: rect, cornerSize: cornerSize))

            // Track
            let trackPath = Path { p in p.addRoundedRect(in: rect, cornerSize: cornerSize) }
            context.fill(trackPath, with: .color(Self.trackColor))

            // Fill
            let fillWidth = size.width * self.fillPercent / 100
            if fillWidth > 0 {
                let fillRect = CGRect(x: 0, y: 0, width: min(fillWidth, size.width), height: size.height)
                let fillPath = Path { p in p.addRoundedRect(in: fillRect, cornerSize: cornerSize) }
                context.fill(fillPath, with: .color(self.tint))
            }

            // Reserve tick: a thin vertical marker at the reserve boundary, skipped at the extremes
            // where it would overlap the rounded ends.
            if let reserve = self.reservePercent {
                let clamped = Self.clamp(reserve)
                if clamped > 0, clamped < 100 {
                    let x = size.width * clamped / 100
                    let tickRect = Self.reserveTickRect(x: x, size: size, scale: scale)
                    let tickPath = Path { p in p.addRect(tickRect) }
                    context.fill(tickPath, with: .color(Self.reserveTickColor))
                }
            }
        }
        .frame(height: 6)
        .accessibilityElement()
        .accessibilityLabel(self.showUsed ? "Used" : "Remaining")
        .accessibilityValue("\(Int(self.fillPercent.rounded())) percent")
    }

    // MARK: - Geometry

    /// A pixel-aligned thin vertical rect for the reserve tick, centered on `x` and spanning most of
    /// the bar height.
    private static func reserveTickRect(x: CGFloat, size: CGSize, scale rawScale: CGFloat) -> CGRect {
        let scale = max(rawScale, 1)
        let width = max(1 / scale, 1)
        let height = min(size.height, max(1 / scale, size.height * 0.55))
        let align: (CGFloat) -> CGFloat = { value in (value * scale).rounded() / scale }

        return CGRect(
            x: align(x - width / 2),
            y: align((size.height - height) / 2),
            width: width,
            height: align(height))
    }

    // MARK: - Colors

    /// Subtle neutral track behind the fill.
    private static let trackColor = Color.primary.opacity(0.12)

    /// Muted tick color so the reserve marker reads against both track and fill.
    private static let reserveTickColor = Color.primary.opacity(0.32)

    // MARK: - Helpers

    private static func clamp(_ value: Double) -> Double {
        min(100, max(0, value))
    }
}

#if DEBUG
#Preview("Gauge progress bars") {
    VStack(alignment: .leading, spacing: 12) {
        GaugeProgressBar(usedPercent: 32, showUsed: true, reservePercent: nil, tint: .green)
        GaugeProgressBar(usedPercent: 78, showUsed: true, reservePercent: 60, tint: .orange)
        GaugeProgressBar(usedPercent: 78, showUsed: false, reservePercent: 60, tint: .green)
        GaugeProgressBar(usedPercent: 100, showUsed: true, reservePercent: nil, tint: .red)
    }
    .padding()
    .frame(width: 240)
}
#endif
