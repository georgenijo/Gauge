import CodexBarCore
import Foundation
import Testing
@testable import Gauge

/// Offline tests for `GaugeFormat`'s pure string helpers.
///
/// Every input is fixed and every reference time is injected, so these never touch the network,
/// keychain, cookies, or the wall clock. They pin the exact strings Gauge renders so a behavior
/// change in CodexBarCore's `UsageFormatter` surfaces here.
@Suite("GaugeFormat")
struct GaugeFormatTests {
    // MARK: - Percent

    @Test
    func `percentText renders remaining by default and used when toggled`() {
        #expect(GaugeFormat.percentText(usedPercent: 23, showUsed: false) == "77% left")
        #expect(GaugeFormat.percentText(usedPercent: 23, showUsed: true) == "23% used")
    }

    @Test
    func `percentLeft / percentUsed convenience wrappers`() {
        #expect(GaugeFormat.percentLeft(40) == "60% left")
        #expect(GaugeFormat.percentUsed(40) == "40% used")
    }

    @Test
    func `percent clamps out-of-range input to 0...100`() {
        #expect(GaugeFormat.percentText(usedPercent: 130, showUsed: true) == "100% used")
        #expect(GaugeFormat.percentText(usedPercent: -10, showUsed: true) == "0% used")
        #expect(GaugeFormat.percentText(usedPercent: 130, showUsed: false) == "0% left")
        #expect(GaugeFormat.percentText(usedPercent: -10, showUsed: false) == "100% left")
    }

    // MARK: - Reset timing (countdown)

    @Test
    func `resetLine returns nil for a nil date`() {
        #expect(GaugeFormat.resetLine(for: nil) == nil)
    }

    @Test
    func `resetLine countdown formats minutes / hours+minutes / days+hours`() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        #expect(
            GaugeFormat.resetLine(for: now.addingTimeInterval(45 * 60), now: now) == "Resets in 45m")
        #expect(
            GaugeFormat.resetLine(
                for: now.addingTimeInterval((1 * 60 + 48) * 60), now: now) == "Resets in 1h 48m")
        #expect(
            GaugeFormat.resetLine(
                for: now.addingTimeInterval((24 + 13) * 3600), now: now) == "Resets in 1d 13h")
    }

    @Test
    func `resetLine renders 'Resets now' when the reset is in the past`() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(GaugeFormat.resetLine(for: now.addingTimeInterval(-60), now: now) == "Resets now")
    }

    @Test
    func `resetLine(for:resetDescription:) falls back to description when no timestamp`() {
        #expect(
            GaugeFormat.resetLine(
                for: nil,
                resetDescription: "Resets in 3 days") == "Resets in 3 days")
        // No date and no description => nil.
        #expect(GaugeFormat.resetLine(for: nil, resetDescription: nil) == nil)
        #expect(GaugeFormat.resetLine(for: nil, resetDescription: "  ") == nil)
    }

    // MARK: - Reserve

    @Test
    func `reservePercentText formats a non-zero reserve and rounds`() {
        #expect(GaugeFormat.reservePercentText(12) == "12% in reserve")
        #expect(GaugeFormat.reservePercentText(12.4) == "12% in reserve")
        #expect(GaugeFormat.reservePercentText(150) == "100% in reserve")
    }

    @Test
    func `reservePercentText returns nil for nil or sub-rounding reserve`() {
        #expect(GaugeFormat.reservePercentText(nil) == nil)
        #expect(GaugeFormat.reservePercentText(0) == nil)
        #expect(GaugeFormat.reservePercentText(0.4) == nil)
    }

    // MARK: - Currency & tokens

    @Test
    func `usd formats USD and handles nil`() {
        #expect(GaugeFormat.usd(29.89) == "$29.89")
        #expect(GaugeFormat.usd(-5) == "-$5.00")
        #expect(GaugeFormat.usd(0) == "$0.00")
        #expect(GaugeFormat.usd(nil) == nil)
    }

    @Test
    func `currency honors the supplied currency code`() {
        #expect(GaugeFormat.currency(29.89, currencyCode: "USD") == "$29.89")
        #expect(GaugeFormat.currency(nil, currencyCode: "USD") == nil)
    }

    @Test
    func `compactTokens abbreviates by magnitude and handles nil`() {
        #expect(GaugeFormat.compactTokens(1_800_000_000) == "1.8B")
        #expect(GaugeFormat.compactTokens(29_000_000) == "29M")
        #expect(GaugeFormat.compactTokens(3400) == "3.4K")
        #expect(GaugeFormat.compactTokens(842) == "842")
        #expect(GaugeFormat.compactTokens(nil) == nil)
    }

    // MARK: - Freshness

    @Test
    func `updatedAgo renders 'just now' under a minute`() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(GaugeFormat.updatedAgo(now.addingTimeInterval(-30), now: now) == "Updated just now")
    }

    // MARK: - Plans & models

    @Test
    func `planName cleans boilerplate and returns nil for empty input`() {
        #expect(GaugeFormat.planName("Claude Max") == "Max")
        #expect(GaugeFormat.planName(nil) == nil)
        #expect(GaugeFormat.planName("   ") == nil)
    }

    @Test
    func `modelName strips trailing date stamps and returns nil for empty input`() {
        #expect(GaugeFormat.modelName("claude-sonnet-4-20250514") == "claude-sonnet-4")
        #expect(GaugeFormat.modelName(nil) == nil)
        #expect(GaugeFormat.modelName("  ") == nil)
    }
}
