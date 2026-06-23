import Foundation

enum GaugeSource: Equatable {
    case oauth // local Claude CLI OAuth (keychain / ~/.claude/.credentials.json)
    case browser(String) // a claude.ai browser session; String = browser name
    case manualToken(String) // user-pasted token; String = token
}

struct GaugeAccount: Identifiable, Equatable {
    let id: String // stable key (email if known else source-derived)
    let label: String // display label
    let source: GaugeSource
}

enum GaugeBarKind: Equatable { case usage; case extraUsage }

struct GaugeBar: Identifiable, Equatable {
    let id: String // "session" | "weekly" | "sonnet" | "routines" | "reserve"
    let title: String // "Session" | "Weekly" | "Sonnet" | "Daily Routines" | "Extra usage"
    let usedPercent: Double // 0...100
    let resetsAt: Date?
    let resetDescription: String?
    let reservePercent: Double? // "X% in reserve" (from RateWindow.nextRegenPercent), nil if none
    let lastsUntilReset: Bool? // pace verdict; nil if no pace
    let runsOutAt: Date? // when projected to run out, if not lasting
    let kind: GaugeBarKind
}

struct GaugeCostDay: Identifiable, Equatable {
    let id: String // the date string
    let date: Date
    let costUSD: Double
}

struct GaugeCost: Equatable {
    let todayUSD: Double?
    let last30USD: Double?
    let last30Tokens: Int?
    let latestTokens: Int?
    let topModel: String?
    let daily: [GaugeCostDay]
    let historyNote: String // e.g. "Estimated from local Claude logs at API rates"
}

struct GaugeCard: Equatable {
    let accountID: String
    let email: String?
    let plan: String? // Max / Pro / Team / Enterprise / login method
    let organization: String?
    let updatedAt: Date
    let bars: [GaugeBar]
    let cost: GaugeCost?
    let error: String? // populated when the fetch failed
}

enum GaugeMenuBarMetric: String, CaseIterable { case sessionLeft; case weeklyLeft; case both; case iconOnly }
