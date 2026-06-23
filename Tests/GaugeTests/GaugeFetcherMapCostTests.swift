import CodexBarCore
import Foundation
import Testing
@testable import Gauge

/// Offline tests for `GaugeFetcher.mapCost(_:)` — the pure `CostUsageTokenSnapshot` -> `GaugeCost`
/// mapping. Built from public fixture inits; no `CostUsageFetcher`, filesystem, or network.
@Suite("GaugeFetcher.mapCost")
struct GaugeFetcherMapCostTests {
    private static let now = Date(timeIntervalSince1970: 1_700_000_000)

    /// `yyyy-MM-dd` UTC parser mirroring `GaugeFetcher`'s private formatter, for date assertions.
    private static let utcDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static func breakdown(_ name: String, cost: Double?) -> CostUsageDailyReport.ModelBreakdown {
        CostUsageDailyReport.ModelBreakdown(modelName: name, costUSD: cost)
    }

    private static func entry(
        date: String,
        costUSD: Double?,
        breakdowns: [CostUsageDailyReport.ModelBreakdown]? = nil) -> CostUsageDailyReport.Entry
    {
        CostUsageDailyReport.Entry(
            date: date,
            inputTokens: nil,
            outputTokens: nil,
            totalTokens: nil,
            costUSD: costUSD,
            modelsUsed: nil,
            modelBreakdowns: breakdowns)
    }

    private static func snapshot(daily: [CostUsageDailyReport.Entry]) -> CostUsageTokenSnapshot {
        CostUsageTokenSnapshot(
            sessionTokens: 12345,
            sessionCostUSD: 1.23,
            last30DaysTokens: 9_876_543,
            last30DaysCostUSD: 45.67,
            daily: daily,
            updatedAt: self.now)
    }

    @Test
    func `scalar fields and history note pass straight through`() {
        let cost = GaugeFetcher.mapCost(Self.snapshot(daily: []))
        #expect(cost.todayUSD == 1.23)
        #expect(cost.last30USD == 45.67)
        #expect(cost.last30Tokens == 9_876_543)
        #expect(cost.latestTokens == 12345)
        #expect(cost.historyNote == "Estimated from local Claude logs at API rates")
        #expect(cost.daily.isEmpty)
        #expect(cost.topModel == nil)
    }

    @Test
    func `daily entries parse yyyy-MM-dd and keep id/date/cost`() {
        let cost = GaugeFetcher.mapCost(
            Self.snapshot(daily: [
                Self.entry(date: "2026-06-12", costUSD: 3.50),
                Self.entry(date: "2026-06-13", costUSD: 4.25),
            ]))

        #expect(cost.daily.count == 2)
        let first = try? #require(cost.daily.first)
        #expect(first?.id == "2026-06-12")
        #expect(first?.costUSD == 3.50)
        #expect(first?.date == Self.utcDayFormatter.date(from: "2026-06-12"))
    }

    @Test
    func `daily skips entries with no cost or an unparseable date`() {
        let cost = GaugeFetcher.mapCost(
            Self.snapshot(daily: [
                Self.entry(date: "2026-06-12", costUSD: 3.50), // kept
                Self.entry(date: "2026-06-13", costUSD: nil), // dropped: no cost
                Self.entry(date: "not-a-date", costUSD: 9.99), // dropped: bad date
            ]))
        #expect(cost.daily.map(\.id) == ["2026-06-12"])
    }

    @Test
    func `topModel sums costUSD across days and picks the highest`() {
        let cost = GaugeFetcher.mapCost(
            Self.snapshot(daily: [
                Self.entry(
                    date: "2026-06-12",
                    costUSD: 5,
                    breakdowns: [
                        Self.breakdown("claude-opus", cost: 2),
                        Self.breakdown("claude-sonnet", cost: 3),
                    ]),
                Self.entry(
                    date: "2026-06-13",
                    costUSD: 4,
                    breakdowns: [
                        // Opus pulls ahead over two days: 2 + 3 = 5 > sonnet 3 + 1 = 4.
                        Self.breakdown("claude-opus", cost: 3),
                        Self.breakdown("claude-sonnet", cost: 1),
                    ]),
            ]))
        #expect(cost.topModel == "claude-opus")
    }

    @Test
    func `topModel treats a nil breakdown cost as zero`() {
        let cost = GaugeFetcher.mapCost(
            Self.snapshot(daily: [
                Self.entry(
                    date: "2026-06-12",
                    costUSD: 5,
                    breakdowns: [
                        Self.breakdown("claude-opus", cost: nil), // treated as 0
                        Self.breakdown("claude-sonnet", cost: 0.01),
                    ]),
            ]))
        #expect(cost.topModel == "claude-sonnet")
    }

    @Test
    func `topModel is nil when no entry carries a breakdown`() {
        let cost = GaugeFetcher.mapCost(
            Self.snapshot(daily: [
                Self.entry(date: "2026-06-12", costUSD: 5),
            ]))
        #expect(cost.topModel == nil)
    }
}
