import SwiftUI

/// Gauge's SwiftUI entry point.
///
/// Owns the single ``GaugeStore`` (the app-wide observable state container) and
/// wires it into two scenes:
/// - A ``MenuBarExtra`` (window style) whose dropdown shows ``GaugeMenuContent``
///   and whose menu-bar label is computed from the store's current selection and
///   the user's ``GaugeMenuBarMetric`` preference.
/// - A ``Settings`` scene hosting ``GaugeSettingsView``.
///
/// The store is created with ``State`` (the correct ownership for an
/// `@MainActor @Observable` reference type) and its ``GaugeStore/start()`` is
/// invoked from `init` at app launch (see the initializer note for why it must
/// not be deferred to the menu content's lifecycle).
@main
struct GaugeApp: App {
    /// The app-wide state container. `@State` is the correct ownership for an
    /// `@Observable` reference type so SwiftUI keeps it alive for the app's lifetime.
    @State private var store: GaugeStore

    /// Create the store and start it at app launch.
    ///
    /// `start()` must run proactively, NOT from the menu content's `.task`: in a `MenuBarExtra`
    /// the dropdown content view is only instantiated when the user opens the menu, so attaching
    /// startup there would leave the app idle (no refresh, empty menu-bar label, no Keychain grant)
    /// until the first click. Kicking it off in `init` arms the refresh timer and runs the first
    /// fetch immediately when the app launches.
    init() {
        let store = GaugeStore()
        store.start()
        _store = State(initialValue: store)
    }

    var body: some Scene {
        MenuBarExtra {
            GaugeMenuContent(store: self.store)
                // Refresh whenever the menu is opened, on top of the periodic timer.
                // `refresh()` no-ops if one is already in flight, so this is safe.
                    .task { await self.store.refresh() }
        } label: {
            GaugeMenuBarLabel(store: self.store)
        }
        .menuBarExtraStyle(.window)

        Settings {
            GaugeSettingsView(store: self.store)
        }
    }
}

/// The menu-bar title view.
///
/// Renders either a compact usage string (e.g. `"77%"`, `"77% / 90%"`) or a
/// gauge glyph, depending on ``GaugeStore/menuBarMetric`` and what data the
/// currently selected card exposes. Falls back to the gauge glyph whenever the
/// requested percentage is unavailable so the menu-bar item is never empty.
private struct GaugeMenuBarLabel: View {
    let store: GaugeStore

    var body: some View {
        if let text = Self.title(for: self.store.selectedCard, metric: self.store.menuBarMetric) {
            Text(text)
        } else {
            Image(systemName: "gauge.medium")
        }
    }

    /// Builds the menu-bar title string, or `nil` to request the icon fallback.
    ///
    /// - For ``GaugeMenuBarMetric/iconOnly`` (or a missing card) returns `nil`.
    /// - For ``GaugeMenuBarMetric/sessionLeft`` returns the session bar's remaining
    ///   percent, e.g. `"77%"`.
    /// - For ``GaugeMenuBarMetric/weeklyLeft`` returns the weekly bar's remaining percent.
    /// - For ``GaugeMenuBarMetric/both`` joins session and weekly, e.g. `"77% / 90%"`,
    ///   degrading to whichever single value exists.
    static func title(for card: GaugeCard?, metric: GaugeMenuBarMetric) -> String? {
        guard metric != .iconOnly, let card else { return nil }

        switch metric {
        case .iconOnly:
            return nil
        case .sessionLeft:
            return self.percent(of: card, barID: "session")
        case .weeklyLeft:
            return self.percent(of: card, barID: "weekly")
        case .both:
            let session = self.percent(of: card, barID: "session")
            let weekly = self.percent(of: card, barID: "weekly")
            switch (session, weekly) {
            case let (s?, w?): return "\(s) / \(w)"
            case let (s?, nil): return s
            case let (nil, w?): return w
            case (nil, nil): return nil
            }
        }
    }

    /// Compact remaining-percent string for the bar with the given id, e.g. `"77%"`.
    ///
    /// Returns `nil` when the card has no bar with that id. Remaining is `100 - usedPercent`,
    /// clamped to `0...100` and rounded to a whole number.
    private static func percent(of card: GaugeCard, barID: String) -> String? {
        guard let bar = card.bars.first(where: { $0.id == barID }) else { return nil }
        let remaining = min(100, max(0, 100 - bar.usedPercent))
        return "\(Int(remaining.rounded()))%"
    }
}
