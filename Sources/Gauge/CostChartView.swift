import Charts
import SwiftUI

/// A compact, minimal bar chart of daily local-cost estimates.
///
/// Renders one ``Charts/BarMark`` per ``GaugeCostDay`` (x = day, y = cost in USD)
/// using a gold/brown tint that mirrors the CodexBar cost-history chart. The chart is
/// deliberately axis-free and short (~60pt) so it reads as an inline sparkline inside a
/// card rather than a full data-explorer view.
///
/// When there is no data, a thin muted caption is shown instead of an empty plot.
struct GaugeCostChart: View {
    /// Daily cost points to plot. Order is irrelevant; the view sorts ascending by date.
    let days: [GaugeCostDay]

    /// Approximate plot height in points. Kept small so the chart sits as a sparkline.
    private static let chartHeight: CGFloat = 60

    /// Gold/brown bar tint matching the Claude/CodexBar branding (terracotta gold).
    private static let barTint = Color(red: 204 / 255, green: 124 / 255, blue: 94 / 255)

    var body: some View {
        // Drop non-positive points so the chart never renders empty/negative bars, and
        // sort ascending so the time axis flows left-to-right regardless of input order.
        let points = self.days
            .filter { $0.costUSD > 0 }
            .sorted { $0.date < $1.date }

        if points.isEmpty {
            Text("No local cost data")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        } else {
            Chart(points) { day in
                BarMark(
                    x: .value("Day", day.date, unit: .day),
                    y: .value("Cost", day.costUSD))
                    .foregroundStyle(Self.barGradient)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .frame(height: Self.chartHeight)
            .accessibilityLabel("Daily cost estimate")
            .accessibilityValue(Self.accessibilityValue(points: points))
        }
    }

    /// A soft top-to-bottom gold/brown gradient so bars read with a little depth.
    private static var barGradient: LinearGradient {
        LinearGradient(
            colors: [barTint, barTint.opacity(0.55)],
            startPoint: .top,
            endPoint: .bottom)
    }

    /// A short spoken summary for assistive technologies.
    private static func accessibilityValue(points: [GaugeCostDay]) -> String {
        let total = points.reduce(0) { $0 + $1.costUSD }
        return String(format: "%d days, $%.2f total", points.count, total)
    }
}
