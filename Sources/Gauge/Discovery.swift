import CodexBarCore
import Foundation

/// Enumerates the Claude account Gauge shows.
///
/// Gauge is single-account by design: it surfaces **only** the local Claude CLI OAuth login.
/// Discovery does no I/O and never prompts — the first real fetch (`loadLatestUsage`) performs the
/// Keychain read that triggers the one-time macOS "Claude Code-credentials" grant. Because there is
/// exactly one account, the menu's account switcher never appears.
struct GaugeDiscovery {
    /// Stable id for the single account; kept constant so persisted usage history stays attributed.
    static let oauthAccountID = "claude.oauth"

    /// `browserDetection` is accepted for call-site compatibility (the fetcher still needs one) but
    /// discovery itself no longer inspects browsers.
    init(browserDetection: BrowserDetection = BrowserDetection()) {}

    /// The single Claude account. `async` only for call-site compatibility; it performs no work.
    func discover() async -> [GaugeAccount] {
        Self.discoverAccounts()
    }

    /// Returns the one OAuth-backed Claude account.
    static func discoverAccounts() -> [GaugeAccount] {
        [GaugeAccount(id: self.oauthAccountID, label: "Claude", source: .oauth)]
    }
}
