import CodexBarCore
import Foundation

/// Pure, `Sendable` formatting helpers for Gauge's UI strings.
///
/// Wherever CodexBarCore's `UsageFormatter` already produces the exact string Gauge needs,
/// these helpers delegate to it so behavior (locale handling, rounding, abbreviations) stays
/// identical to the rest of CodexBar. Anything `UsageFormatter` does not cover is hand-rolled
/// here. No UI frameworks are imported; every function is a pure value transform.
enum GaugeFormat {
    // MARK: - Percent

    /// Percent text honoring a "show used" toggle, e.g. `"77% left"` or `"23% used"`.
    ///
    /// - Parameters:
    ///   - usedPercent: The consumed percentage in the range `0...100`.
    ///   - showUsed: When `true`, renders the used percentage; otherwise the remaining percentage.
    /// - Returns: A string like `"77% left"` (default) or `"23% used"`.
    static func percentText(usedPercent: Double, showUsed: Bool) -> String {
        let clamped = min(100, max(0, usedPercent))
        return UsageFormatter.usageLine(
            remaining: 100 - clamped,
            used: clamped,
            showUsed: showUsed)
    }

    /// Convenience for the remaining percentage of a `GaugeBar`, e.g. `"77% left"`.
    static func percentLeft(_ usedPercent: Double) -> String {
        self.percentText(usedPercent: usedPercent, showUsed: false)
    }

    /// Convenience for the used percentage of a `GaugeBar`, e.g. `"23% used"`.
    static func percentUsed(_ usedPercent: Double) -> String {
        self.percentText(usedPercent: usedPercent, showUsed: true)
    }

    // MARK: - Reset timing

    /// Countdown-style reset line for a date, e.g. `"Resets in 1h 48m"` / `"Resets in 1d 13h"`.
    ///
    /// Returns `nil` when `resetsAt` is `nil`. When the reset is in the past, renders `"Resets now"`.
    /// - Parameters:
    ///   - resetsAt: The reset timestamp, if known.
    ///   - now: The reference time used to compute the countdown.
    static func resetLine(for resetsAt: Date?, now: Date = .init()) -> String? {
        guard let resetsAt else { return nil }
        let window = RateWindow(
            usedPercent: 0,
            windowMinutes: nil,
            resetsAt: resetsAt,
            resetDescription: nil)
        return UsageFormatter.resetLine(for: window, style: .countdown, now: now)
    }

    /// Absolute-style reset line for a date, e.g. `"Resets tomorrow, 9:00 AM"` / `"Resets Jun 16, 3:00 PM"`.
    ///
    /// Returns `nil` when `resetsAt` is `nil`.
    /// - Parameters:
    ///   - resetsAt: The reset timestamp, if known.
    ///   - now: The reference time used to phrase today/tomorrow.
    static func resetLineAbsolute(for resetsAt: Date?, now: Date = .init()) -> String? {
        guard let resetsAt else { return nil }
        let window = RateWindow(
            usedPercent: 0,
            windowMinutes: nil,
            resetsAt: resetsAt,
            resetDescription: nil)
        return UsageFormatter.resetLine(for: window, style: .absolute, now: now)
    }

    /// Reset line that prefers a precise timestamp but falls back to a provider-supplied description.
    ///
    /// Mirrors `UsageFormatter.resetLine(for:style:now:)`: if `resetsAt` is present it is rendered in the
    /// chosen `style`; otherwise a non-empty `resetDescription` is normalized into a `"Resets …"` line.
    /// - Parameters:
    ///   - resetsAt: The reset timestamp, if known.
    ///   - resetDescription: A textual fallback (e.g. from a CLI scrape) used when no timestamp exists.
    ///   - style: Countdown or absolute presentation. Defaults to countdown.
    ///   - now: The reference time.
    static func resetLine(
        for resetsAt: Date?,
        resetDescription: String?,
        style: ResetTimeDisplayStyle = .countdown,
        now: Date = .init()) -> String?
    {
        let window = RateWindow(
            usedPercent: 0,
            windowMinutes: nil,
            resetsAt: resetsAt,
            resetDescription: resetDescription)
        return UsageFormatter.resetLine(for: window, style: style, now: now)
    }

    // MARK: - Reserve

    /// "In reserve" text from a `RateWindow.nextRegenPercent` value, e.g. `"12% in reserve"`.
    ///
    /// Returns `nil` when no reserve percentage is available or it rounds to zero.
    /// - Parameter reservePercent: The percentage held in reserve, typically `0...100`.
    static func reservePercentText(_ reservePercent: Double?) -> String? {
        guard let reservePercent else { return nil }
        let clamped = min(100, max(0, reservePercent))
        guard clamped.rounded() > 0 else { return nil }
        return String(format: "%.0f%% in reserve", clamped)
    }

    // MARK: - Currency & tokens

    /// USD amount, e.g. `"$29.89"`. Returns `nil` when the input is `nil`.
    ///
    /// Delegates to `UsageFormatter.usdString(_:)` for locale-stable, sign-aware formatting.
    /// - Parameter value: The dollar amount, or `nil`.
    static func usd(_ value: Double?) -> String? {
        guard let value else { return nil }
        return UsageFormatter.usdString(value)
    }

    /// Currency amount with an explicit currency code, e.g. `"$29.89"` / `"€29,89"`-equivalent.
    ///
    /// Returns `nil` when the input is `nil`. Delegates to `UsageFormatter.currencyString(_:currencyCode:)`.
    /// - Parameters:
    ///   - value: The amount, or `nil`.
    ///   - currencyCode: An ISO 4217 currency code (e.g. `"USD"`).
    static func currency(_ value: Double?, currencyCode: String) -> String? {
        guard let value else { return nil }
        return UsageFormatter.currencyString(value, currencyCode: currencyCode)
    }

    /// Compact token count, e.g. `"1.8B"` / `"29M"` / `"3.4K"`. Returns `nil` when the input is `nil`.
    ///
    /// Delegates to `UsageFormatter.tokenCountString(_:)`; values under 1,000 are grouped (e.g. `"842"`).
    /// - Parameter value: The token count, or `nil`.
    static func compactTokens(_ value: Int?) -> String? {
        guard let value else { return nil }
        return UsageFormatter.tokenCountString(value)
    }

    // MARK: - Freshness

    /// "Updated" freshness line, e.g. `"Updated 2m ago"` / `"Updated just now"`.
    ///
    /// Delegates to `UsageFormatter.updatedString(from:now:)` which adapts the unit by recency.
    /// - Parameters:
    ///   - date: The timestamp of the last successful update.
    ///   - now: The reference time.
    static func updatedAgo(_ date: Date, now: Date = .init()) -> String {
        UsageFormatter.updatedString(from: date, now: now)
    }

    // MARK: - Plans & models

    /// Cleans a raw plan/login string for display, e.g. stripping `"Claude"`/`"plan"` boilerplate.
    ///
    /// Delegates to `UsageFormatter.cleanPlanName(_:)`. Returns `nil` for empty input.
    /// - Parameter raw: The raw plan string, or `nil`.
    static func planName(_ raw: String?) -> String? {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let cleaned = UsageFormatter.cleanPlanName(raw)
        return cleaned.isEmpty ? nil : cleaned
    }

    /// Friendly model display name with trailing date/version stamps removed, e.g. `"Claude Sonnet 4"`.
    ///
    /// Delegates to `UsageFormatter.modelDisplayName(_:)`. Returns `nil` for empty input.
    /// - Parameter raw: The raw model identifier, or `nil`.
    static func modelName(_ raw: String?) -> String? {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return UsageFormatter.modelDisplayName(raw)
    }
}
