import CodexBarCore
import Foundation
import Testing
@testable import Gauge

/// Offline tests for `GaugeFetcher.mapBars(_:now:)` — the pure snapshot -> `[GaugeBar]` mapping.
///
/// Fixtures are built with the public `ClaudeUsageSnapshot` / `RateWindow` / `NamedRateWindow` /
/// `ProviderCostSnapshot` inits. No fetcher, network, keychain, or cookies are involved.
@Suite("GaugeFetcher.mapBars")
struct GaugeFetcherMapBarsTests {
    private static let now = Date(timeIntervalSince1970: 1_700_000_000)

    /// A window resetting `hours` from `now` with the given used percent and (optional) reserve.
    private static func window(
        used: Double,
        hoursFromNow: Double,
        windowMinutes: Int?,
        reserve: Double? = nil) -> RateWindow
    {
        RateWindow(
            usedPercent: used,
            windowMinutes: windowMinutes,
            resetsAt: self.now.addingTimeInterval(hoursFromNow * 3600),
            resetDescription: nil,
            nextRegenPercent: reserve)
    }

    private static func snapshot(
        primary: RateWindow,
        secondary: RateWindow? = nil,
        opus: RateWindow? = nil,
        extra: [NamedRateWindow] = [],
        providerCost: ProviderCostSnapshot? = nil) -> ClaudeUsageSnapshot
    {
        ClaudeUsageSnapshot(
            primary: primary,
            secondary: secondary,
            opus: opus,
            extraRateWindows: extra,
            providerCost: providerCost,
            updatedAt: self.now,
            accountEmail: "test@example.com",
            accountOrganization: "Acme",
            loginMethod: "Claude Max",
            rawText: nil)
    }

    @Test
    func `a primary-only snapshot yields exactly one session bar`() {
        let snap = Self.snapshot(
            primary: Self.window(used: 23, hoursFromNow: 4, windowMinutes: 5 * 60, reserve: 12))
        let bars = GaugeFetcher.mapBars(snap, now: Self.now)

        #expect(bars.count == 1)
        let session = try? #require(bars.first)
        #expect(session?.id == "session")
        #expect(session?.title == "Session")
        #expect(session?.usedPercent == 23)
        #expect(session?.reservePercent == 12)
        #expect(session?.kind == .usage)
    }

    @Test
    func `full snapshot maps bars in the fixed contract order`() {
        let routines = NamedRateWindow(
            id: "daily-routines",
            title: "Daily Routines",
            window: Self.window(used: 10, hoursFromNow: 6, windowMinutes: 24 * 60))
        let providerCost = ProviderCostSnapshot(
            used: 5,
            limit: 20,
            currencyCode: "USD",
            period: "Monthly",
            resetsAt: Self.now.addingTimeInterval(72 * 3600),
            updatedAt: Self.now)

        let snap = Self.snapshot(
            primary: Self.window(used: 23, hoursFromNow: 4, windowMinutes: 5 * 60),
            secondary: Self.window(used: 55, hoursFromNow: 100, windowMinutes: 7 * 24 * 60),
            opus: Self.window(used: 80, hoursFromNow: 100, windowMinutes: 7 * 24 * 60),
            extra: [routines],
            providerCost: providerCost)

        let bars = GaugeFetcher.mapBars(snap, now: Self.now)

        #expect(bars.map(\.id) == ["session", "weekly", "sonnet", "routines", "reserve"])
        #expect(bars.map(\.title) == ["Session", "Weekly", "Sonnet", "Daily Routines", "Extra usage"])
        #expect(bars.map(\.kind) == [.usage, .usage, .usage, .usage, .extraUsage])
    }

    @Test
    func `routines window is matched by id/title heuristic (rout / cowork)`() {
        let coworking = NamedRateWindow(
            id: "coworking-quota",
            title: "Coworking",
            window: Self.window(used: 12, hoursFromNow: 6, windowMinutes: 24 * 60))
        let unrelated = NamedRateWindow(
            id: "something-else",
            title: "Other",
            window: Self.window(used: 99, hoursFromNow: 6, windowMinutes: 24 * 60))

        let matched = GaugeFetcher.mapBars(
            Self.snapshot(
                primary: Self.window(used: 0, hoursFromNow: 4, windowMinutes: 5 * 60),
                extra: [unrelated, coworking]),
            now: Self.now)
        #expect(matched.map(\.id) == ["session", "routines"])
        // The matched routines bar is the coworking one (12%), not the unrelated 99% window.
        #expect(matched.last?.usedPercent == 12)

        let noMatch = GaugeFetcher.mapBars(
            Self.snapshot(
                primary: Self.window(used: 0, hoursFromNow: 4, windowMinutes: 5 * 60),
                extra: [unrelated]),
            now: Self.now)
        #expect(noMatch.map(\.id) == ["session"])
    }

    @Test
    func `reserve bar maps providerCost spend ratio and clamps to 0...100`() {
        let providerCost = ProviderCostSnapshot(
            used: 5,
            limit: 20,
            currencyCode: "USD",
            period: "Monthly",
            updatedAt: Self.now)
        let bars = GaugeFetcher.mapBars(
            Self.snapshot(
                primary: Self.window(used: 0, hoursFromNow: 4, windowMinutes: 5 * 60),
                providerCost: providerCost),
            now: Self.now)
        let reserve = try? #require(bars.last)
        #expect(reserve?.id == "reserve")
        #expect(reserve?.kind == .extraUsage)
        #expect(reserve?.usedPercent == 25) // 5/20 * 100
        #expect(reserve?.resetDescription == "Monthly")

        // Overspend clamps to 100.
        let overspend = ProviderCostSnapshot(used: 40, limit: 20, currencyCode: "USD", updatedAt: Self.now)
        let clamped = GaugeFetcher.mapBars(
            Self.snapshot(
                primary: Self.window(used: 0, hoursFromNow: 4, windowMinutes: 5 * 60),
                providerCost: overspend),
            now: Self.now)
        #expect(clamped.last?.usedPercent == 100)
    }

    @Test
    func `reserve bar is dropped when providerCost is nil or has a non-positive limit`() {
        let zeroLimit = ProviderCostSnapshot(used: 5, limit: 0, currencyCode: "USD", updatedAt: Self.now)
        let bars = GaugeFetcher.mapBars(
            Self.snapshot(
                primary: Self.window(used: 0, hoursFromNow: 4, windowMinutes: 5 * 60),
                providerCost: zeroLimit),
            now: Self.now)
        #expect(bars.map(\.id) == ["session"])

        let none = GaugeFetcher.mapBars(
            Self.snapshot(
                primary: Self.window(used: 0, hoursFromNow: 4, windowMinutes: 5 * 60),
                providerCost: nil),
            now: Self.now)
        #expect(none.map(\.id) == ["session"])
    }

    @Test
    func `a zero-usage window is projected to last until reset (no run-out)`() {
        let bars = GaugeFetcher.mapBars(
            Self.snapshot(
                primary: Self.window(used: 0, hoursFromNow: 4, windowMinutes: 5 * 60)),
            now: Self.now)
        let session = try? #require(bars.first)
        #expect(session?.lastsUntilReset == true)
        #expect(session?.runsOutAt == nil)
    }

    @Test
    func `a window burning fast projects an absolute run-out before reset`() {
        // 90% used with 80% of the 5h window remaining => projected to run out before reset.
        let bars = GaugeFetcher.mapBars(
            Self.snapshot(
                primary: Self.window(used: 90, hoursFromNow: 4, windowMinutes: 5 * 60)),
            now: Self.now)
        let session = try? #require(bars.first)
        #expect(session?.lastsUntilReset == false)
        let runsOut = try? #require(session?.runsOutAt)
        // Run-out is strictly in the future and at/before the reset time.
        #expect((runsOut.map { $0 > Self.now }) == true)
        #expect((runsOut.map { $0 <= Self.now.addingTimeInterval(4 * 3600) }) == true)
    }

    @Test
    func `a window with no reset timestamp has no pace verdict`() {
        let bars = GaugeFetcher.mapBars(
            Self.snapshot(
                primary: RateWindow(
                    usedPercent: 50,
                    windowMinutes: 5 * 60,
                    resetsAt: nil,
                    resetDescription: "Resets soon")),
            now: Self.now)
        let session = try? #require(bars.first)
        #expect(session?.lastsUntilReset == nil)
        #expect(session?.runsOutAt == nil)
        #expect(session?.resetDescription == "Resets soon")
    }
}
