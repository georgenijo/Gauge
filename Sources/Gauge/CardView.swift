import SwiftUI

/// The visual centerpiece of Gauge: a single account's full usage card.
///
/// Renders, top to bottom:
/// 1. A header row — provider/email on the left, plan on the right — with an
///    "Updated …" freshness subtitle.
/// 2. A divider.
/// 3. One ``GaugeBarRow`` per ``GaugeBar`` in `card.bars` (session / weekly /
///    sonnet / routines / extra usage), each pairing a labeled progress bar with
///    its reset and pace lines.
/// 4. A cost block — a two-column summary (today / 30-day cost / 30-day tokens /
///    latest tokens), a ``GaugeCostChart`` sparkline, a "Top model:" line, and the
///    muted history note.
///
/// When `card.error` is non-`nil`, the bars and cost block are replaced by a clean
/// inline error message so a failed fetch never renders a misleadingly empty card.
///
/// The view is purely presentational: it reads a fully-built ``GaugeCard`` and the
/// caller-supplied `showUsed`/`now` inputs and derives every string through
/// ``GaugeFormat`` so formatting stays identical to the rest of CodexBar.
struct GaugeCardView: View {
    /// The fully-built card to render.
    let card: GaugeCard

    /// When `true`, progress bars and percent labels show the *used* portion;
    /// when `false`, they show the *remaining* portion.
    let showUsed: Bool

    /// The reference "now" used for all relative time phrasing (countdowns,
    /// freshness, pace ETAs). Injectable so previews and tests are deterministic.
    let now: Date

    /// Fixed card width matching the menu-card layout in the screenshots.
    private static let cardWidth: CGFloat = 320

    /// - Parameters:
    ///   - card: The fully-built card to render.
    ///   - showUsed: Show the used portion (`true`) or remaining portion (`false`).
    ///   - now: Reference time for relative phrasing. Defaults to the current date.
    init(card: GaugeCard, showUsed: Bool, now: Date = .init()) {
        self.card = card
        self.showUsed = showUsed
        self.now = now
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            self.header

            Divider()

            if let error = self.card.error {
                self.errorBlock(error)
            } else {
                self.barsBlock
                if let cost = self.card.cost {
                    Divider()
                    self.costBlock(cost)
                }
            }
        }
        .padding(16)
        .frame(width: Self.cardWidth, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Header

    /// Identity row: provider/email on the left, plan badge on the right, with an
    /// "Updated …" freshness subtitle beneath the primary line.
    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(self.primaryTitle)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(GaugeFormat.updatedAgo(self.card.updatedAt, now: self.now))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if let plan = GaugeFormat.planName(self.card.plan) {
                Text(plan)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
            }
        }
    }

    /// The primary header label. Gauge is a single Claude account, so this is simply
    /// "Claude" — matching CodexBar's Claude card (which shows the provider name, not the
    /// email, in the header).
    private var primaryTitle: String {
        "Claude"
    }

    // MARK: - Bars

    /// The stack of per-window usage rows.
    private var barsBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(self.card.bars) { bar in
                GaugeBarRow(bar: bar, showUsed: self.showUsed, now: self.now)
            }
        }
    }

    // MARK: - Cost

    /// The cost summary block: two-column figures, a sparkline, the top model, and
    /// the muted provenance note.
    private func costBlock(_ cost: GaugeCost) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    self.costMetric(label: "Today", value: GaugeFormat.usd(cost.todayUSD))
                    self.costMetric(label: "30-day cost", value: GaugeFormat.usd(cost.last30USD))
                }
                VStack(alignment: .leading, spacing: 8) {
                    self.costMetric(label: "30-day tokens", value: GaugeFormat.compactTokens(cost.last30Tokens))
                    self.costMetric(label: "Latest tokens", value: GaugeFormat.compactTokens(cost.latestTokens))
                }
            }

            GaugeCostChart(days: cost.daily)

            if let model = GaugeFormat.modelName(cost.topModel) {
                Text("Top model: \(model)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            if !cost.historyNote.isEmpty {
                Text(cost.historyNote)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// A single label/value cost figure. The value falls back to an em dash when
    /// the underlying figure is unavailable, so the grid never collapses unevenly.
    private func costMetric(label: String, value: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Text(value ?? "—")
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(value == nil ? .secondary : .primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Error

    /// A clean inline error presentation shown in place of bars/cost on failure.
    private func errorBlock(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.callout)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}

#if DEBUG
#Preview("Gauge card") {
    let now = Date()
    let card = GaugeCard(
        accountID: "demo",
        email: "george@example.com",
        plan: "Max",
        organization: "Acme",
        updatedAt: now.addingTimeInterval(-120),
        bars: [
            GaugeBar(
                id: "session",
                title: "Session",
                usedPercent: 23,
                resetsAt: now.addingTimeInterval(60 * 108),
                resetDescription: nil,
                reservePercent: nil,
                lastsUntilReset: true,
                runsOutAt: nil,
                kind: .usage),
            GaugeBar(
                id: "weekly",
                title: "Weekly",
                usedPercent: 78,
                resetsAt: now.addingTimeInterval(60 * 60 * 37),
                resetDescription: nil,
                reservePercent: 12,
                lastsUntilReset: false,
                runsOutAt: now.addingTimeInterval(60 * 60 * 9),
                kind: .usage),
            GaugeBar(
                id: "sonnet",
                title: "Sonnet",
                usedPercent: 94,
                resetsAt: now.addingTimeInterval(60 * 60 * 5),
                resetDescription: nil,
                reservePercent: nil,
                lastsUntilReset: nil,
                runsOutAt: nil,
                kind: .usage),
        ],
        cost: GaugeCost(
            todayUSD: 4.21,
            last30USD: 89.40,
            last30Tokens: 1_842_000_000,
            latestTokens: 142_000,
            topModel: "claude-sonnet-4-20250514",
            daily: (0..<14).map { i in
                GaugeCostDay(
                    id: "d\(i)",
                    date: now.addingTimeInterval(Double(-i) * 86400),
                    costUSD: Double((i * 37) % 20) + 1)
            },
            historyNote: "Estimated from local Claude logs at API rates"),
        error: nil)

    return GaugeCardView(card: card, showUsed: false, now: now)
        .padding()
}
#endif
