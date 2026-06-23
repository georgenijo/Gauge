import CodexBarCore
import Foundation

/// Bridges CodexBarCore usage/cost fetchers to Gauge's fixed `GaugeCard` contract.
///
/// `GaugeFetcher` is the single entry point the rest of Gauge uses to load a card for an account.
/// It fans out two independent fetches — required usage (rate-limit windows) and optional cost
/// (local Claude logs) — concurrently, then maps the Core snapshots onto the `Gauge*` view models
/// defined in `GaugeModels.swift`.
enum GaugeFetcher {
    /// Loads a fully-mapped `GaugeCard` for `account`.
    ///
    /// Usage and cost are fetched in parallel. A usage failure is surfaced via `GaugeCard.error`
    /// with empty bars; a cost failure is treated as optional and leaves `GaugeCard.cost == nil`.
    ///
    /// - Parameters:
    ///   - account: The account (and its source) to fetch for.
    ///   - browserDetection: Shared browser cookie/detection helper from Core.
    ///   - historyDays: How many days of local cost history to scan (clamped by Core to 1...365).
    ///   - now: Reference time for pace/reset projections (injectable for tests).
    static func fetch(
        account: GaugeAccount,
        browserDetection: BrowserDetection,
        historyDays: Int,
        now: Date) async -> GaugeCard
    {
        // Cost is local-only and frequently succeeds even when remote auth fails, so it runs
        // independently of the usage fetch and never blocks the card on its own failure.
        async let costTask: GaugeCost? = Self.loadCost(historyDays: historyDays, now: now)

        let usageResult: Result<ClaudeUsageSnapshot, Error>
        do {
            let fetcher = Self.makeUsageFetcher(source: account.source, browserDetection: browserDetection)
            usageResult = try await .success(fetcher.loadLatestUsage())
        } catch {
            usageResult = .failure(error)
        }

        let cost = await costTask

        switch usageResult {
        case let .success(snapshot):
            return GaugeCard(
                accountID: account.id,
                email: snapshot.accountEmail,
                plan: Self.planLabel(from: snapshot.loginMethod),
                organization: snapshot.accountOrganization,
                updatedAt: snapshot.updatedAt,
                bars: Self.mapBars(snapshot, now: now),
                cost: cost,
                error: nil)
        case let .failure(error):
            return GaugeCard(
                accountID: account.id,
                email: nil,
                plan: nil,
                organization: nil,
                updatedAt: now,
                bars: [],
                cost: cost,
                error: error.localizedDescription)
        }
    }

    // MARK: - Usage fetcher construction

    /// Builds a `ClaudeUsageFetcher` configured for the account's source.
    ///
    /// - `.oauth`: local Claude CLI OAuth credentials (keychain / `~/.claude/.credentials.json`).
    /// - `.browser`: claude.ai cookies read from the named browser (web API).
    /// - `.manualToken`: a pasted session key routes to the web API via `manualCookieHeader`;
    ///   a pasted OAuth access token (`sk-ant-oat…`) routes to the OAuth path, which reads the
    ///   local credential store (there is no Core hook to inject a raw OAuth token).
    private static func makeUsageFetcher(
        source: GaugeSource,
        browserDetection: BrowserDetection) -> ClaudeUsageFetcher
    {
        switch source {
        case .oauth:
            return ClaudeUsageFetcher(
                browserDetection: browserDetection,
                dataSource: .oauth,
                useWebExtras: true)
        case .browser:
            return ClaudeUsageFetcher(
                browserDetection: browserDetection,
                dataSource: .web,
                useWebExtras: true)
        case let .manualToken(token):
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            if Self.isOAuthAccessToken(trimmed) {
                return ClaudeUsageFetcher(
                    browserDetection: browserDetection,
                    dataSource: .oauth,
                    useWebExtras: true)
            }
            return ClaudeUsageFetcher(
                browserDetection: browserDetection,
                dataSource: .web,
                useWebExtras: true,
                manualCookieHeader: Self.cookieHeader(forSessionToken: trimmed))
        }
    }

    /// OAuth access tokens are minted by `claude setup-token` and carry the `sk-ant-oat` prefix.
    private static func isOAuthAccessToken(_ token: String) -> Bool {
        token.hasPrefix("sk-ant-oat")
    }

    /// Normalizes a pasted session token into a `Cookie` header value (`sessionKey=…`).
    /// Pass through anything that already looks like a cookie header.
    private static func cookieHeader(forSessionToken token: String) -> String {
        if token.contains("sessionKey=") || token.contains("=") {
            return token
        }
        return "sessionKey=\(token)"
    }

    // MARK: - Bar mapping

    /// Maps a `ClaudeUsageSnapshot` onto the ordered list of `GaugeBar`s the UI renders.
    ///
    /// Order/identity is fixed by the contract:
    /// session=primary, weekly=secondary, sonnet=opus, routines=first matching extra window,
    /// reserve=`providerCost` (rendered as an `.extraUsage` bar).
    ///
    /// Pure and dependency-free (no network/keychain): exposed `internal` so tests can drive it
    /// from a fixture `ClaudeUsageSnapshot`.
    static func mapBars(_ snapshot: ClaudeUsageSnapshot, now: Date) -> [GaugeBar] {
        var bars: [GaugeBar] = []

        bars.append(Self.makeUsageBar(
            id: "session",
            title: "Session",
            window: snapshot.primary,
            now: now))

        if let secondary = snapshot.secondary {
            bars.append(Self.makeUsageBar(
                id: "weekly",
                title: "Weekly",
                window: secondary,
                now: now))
        }

        if let opus = snapshot.opus {
            bars.append(Self.makeUsageBar(
                id: "sonnet",
                title: "Sonnet",
                window: opus,
                now: now))
        }

        if let routines = Self.routinesWindow(in: snapshot.extraRateWindows) {
            bars.append(Self.makeUsageBar(
                id: "routines",
                title: "Daily Routines",
                window: routines.window,
                now: now))
        }

        if let reserve = Self.makeReserveBar(from: snapshot.providerCost) {
            bars.append(reserve)
        }

        return bars
    }

    /// Builds a standard usage bar from a `RateWindow`, attaching pace + reserve metadata.
    private static func makeUsageBar(
        id: String,
        title: String,
        window: RateWindow,
        now: Date) -> GaugeBar
    {
        let pace = UsagePace.weekly(window: window, now: now)
        return GaugeBar(
            id: id,
            title: title,
            usedPercent: window.usedPercent,
            resetsAt: window.resetsAt,
            resetDescription: window.resetDescription,
            reservePercent: window.nextRegenPercent,
            lastsUntilReset: pace?.willLastToReset,
            runsOutAt: Self.runsOutAt(pace: pace, now: now),
            kind: .usage)
    }

    /// The first extra rate window that looks like the "Daily Routines" / co-working product bar.
    private static func routinesWindow(in windows: [NamedRateWindow]) -> NamedRateWindow? {
        windows.first { window in
            let haystack = (window.id + " " + window.title).lowercased()
            return haystack.contains("rout") || haystack.contains("cowork")
        }
    }

    /// Maps Claude "Extra usage" spend (`ProviderCostSnapshot`) into the reserve bar.
    /// `usedPercent` is the spend ratio; `nextRegenAmount` is not a percent and is intentionally dropped.
    private static func makeReserveBar(from cost: ProviderCostSnapshot?) -> GaugeBar? {
        guard let cost, cost.limit > 0 else { return nil }
        let usedPercent = min(100, max(0, (cost.used / cost.limit) * 100))
        return GaugeBar(
            id: "reserve",
            title: "Extra usage",
            usedPercent: usedPercent,
            resetsAt: cost.resetsAt,
            resetDescription: cost.period,
            reservePercent: nil,
            lastsUntilReset: nil,
            runsOutAt: nil,
            kind: .extraUsage)
    }

    /// Converts a pace ETA into an absolute "runs out" timestamp, or `nil` when it lasts to reset.
    private static func runsOutAt(pace: UsagePace?, now: Date) -> Date? {
        guard let pace, !pace.willLastToReset, let eta = pace.etaSeconds else { return nil }
        return now.addingTimeInterval(eta)
    }

    // MARK: - Plan label

    /// Surfaces the snapshot's login method as a human plan label, normalizing recognized
    /// Claude plans to their compact form (Max / Pro / Team / Enterprise / Ultra).
    private static func planLabel(from loginMethod: String?) -> String? {
        guard let loginMethod else { return nil }
        let trimmed = loginMethod.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let plan = ClaudePlan.fromCompatibilityLoginMethod(trimmed) {
            return plan.compactLoginMethod
        }
        return trimmed
    }

    // MARK: - Cost mapping

    /// Loads and maps the local Claude cost snapshot. Returns `nil` on any failure since cost is optional.
    private static func loadCost(historyDays: Int, now: Date) async -> GaugeCost? {
        do {
            let snapshot = try await CostUsageFetcher().loadTokenSnapshot(
                provider: .claude,
                now: now,
                historyDays: historyDays)
            return Self.mapCost(snapshot)
        } catch {
            return nil
        }
    }

    /// Maps a `CostUsageTokenSnapshot` onto the `GaugeCost` view model.
    ///
    /// Pure and dependency-free: exposed `internal` so tests can drive it from a fixture snapshot.
    static func mapCost(_ snapshot: CostUsageTokenSnapshot) -> GaugeCost {
        let days = Self.makeDailyCosts(from: snapshot.daily)
        return GaugeCost(
            todayUSD: snapshot.sessionCostUSD,
            last30USD: snapshot.last30DaysCostUSD,
            last30Tokens: snapshot.last30DaysTokens,
            latestTokens: snapshot.sessionTokens,
            topModel: Self.topModel(in: snapshot.daily),
            daily: days,
            historyNote: "Estimated from local Claude logs at API rates")
    }

    /// Parses each daily entry's `"yyyy-MM-dd"` date string and keeps only entries with a cost.
    private static func makeDailyCosts(from entries: [CostUsageDailyReport.Entry]) -> [GaugeCostDay] {
        entries.compactMap { entry in
            guard let cost = entry.costUSD,
                  let date = Self.dateFormatter.date(from: entry.date)
            else { return nil }
            return GaugeCostDay(id: entry.date, date: date, costUSD: cost)
        }
    }

    /// The single highest-cost model name aggregated across every day's model breakdowns.
    private static func topModel(in entries: [CostUsageDailyReport.Entry]) -> String? {
        var totals: [String: Double] = [:]
        for entry in entries {
            guard let breakdowns = entry.modelBreakdowns else { continue }
            for breakdown in breakdowns {
                totals[breakdown.modelName, default: 0] += breakdown.costUSD ?? 0
            }
        }
        return totals.max { lhs, rhs in lhs.value < rhs.value }?.key
    }

    /// Fixed parser for daily cost date strings (`"yyyy-MM-dd"`, POSIX/UTC for stability).
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}
