import CodexBarCore
import SwiftUI

/// The dropdown body shown by Gauge's `MenuBarExtra(.window)`.
///
/// Composition, top to bottom:
///   1. An optional slim account switcher (`Picker`), shown only when more than one account exists.
///   2. The selected account's ``GaugeCardView`` — or a "Sign in to Claude" empty state when there
///      are no accounts at all (and a brief loading state while the first fetch is in flight).
///   3. A footer with Refresh (⌘R), Settings (⌘,) and Quit (⌘Q) actions.
///
/// The whole content is wrapped in a `ScrollView` so a tall card (many bars + a cost section) never
/// clips inside the popover. All state is read from / written to the injected ``GaugeStore`` via
/// `@Bindable`, so the account `Picker` can two-way bind to `store.selectedAccountID`.
struct GaugeMenuContent: View {
    /// The shared observable store driving all of Gauge's UI.
    @Bindable var store: GaugeStore

    /// Fixed popover width, matching the ``GaugeCardView`` card width so the chrome lines up.
    private static let contentWidth: CGFloat = 320

    var body: some View {
        // NOTE: do NOT wrap this in a ScrollView. In `MenuBarExtra(.window)` the popover sizes itself
        // to the content's ideal height, and a ScrollView reports ~0 ideal height — which collapses the
        // whole card to nothing and leaves only the footer visible. A plain VStack lets the window grow
        // to the real card height.
        VStack(alignment: .leading, spacing: 12) {
            if self.store.accounts.count > 1 {
                self.accountSwitcher
                    .padding(.horizontal, 12)
            }

            // The card supplies its own padding + material background, so it sits flush to the
            // popover edges; the lighter states get explicit horizontal padding instead.
            self.content

            Divider()

            self.footer
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
        }
        .padding(.top, 12)
        .frame(width: Self.contentWidth)
    }

    // MARK: - Account switcher

    /// A compact segmented picker bound to ``GaugeStore/selectedAccountID``.
    ///
    /// Only rendered when there is more than one account. The binding tolerates a `nil`
    /// selection by carrying the id as an optional tag so SwiftUI never loses the picker state.
    private var accountSwitcher: some View {
        Picker("Account", selection: self.accountSelection) {
            ForEach(self.store.accounts) { account in
                Text(account.label)
                    .lineLimit(1)
                    .tag(account.id as String?)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
    }

    /// A binding for the account picker that routes writes through ``GaugeStore/select(_:)``.
    ///
    /// Centralizing selection through `select(_:)` keeps any future selection side effects in one
    /// place, and `nil` writes are ignored since the picker only ever offers real account ids.
    private var accountSelection: Binding<String?> {
        Binding(
            get: { self.store.selectedAccountID },
            set: { newValue in
                if let newValue {
                    self.store.select(newValue)
                }
            })
    }

    // MARK: - Card / empty state

    /// The selected card, or the appropriate empty state when nothing is selected/available.
    @ViewBuilder
    private var content: some View {
        if let card = self.store.selectedCard {
            GaugeCardView(card: card, showUsed: self.store.showUsed)
        } else if self.store.accounts.isEmpty {
            self.emptyState
        } else {
            // Accounts exist but the card hasn't landed yet (first refresh still in flight).
            self.loadingState
        }
    }

    /// "Sign in to Claude" empty state shown when no accounts were discovered.
    private var emptyState: some View {
        VStack(alignment: .center, spacing: 8) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
            Text("Sign in to Claude")
                .font(.headline)
            Text("Log in with the Claude CLI, sign in to claude.ai in a browser, or add a token in Settings.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .padding(.horizontal, 12)
    }

    /// Placeholder while the first refresh is still resolving the selected card.
    private var loadingState: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("Loading usage…")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .padding(.horizontal, 12)
    }

    // MARK: - Footer

    /// Footer action row: Refresh, Settings, Quit.
    private var footer: some View {
        HStack(spacing: 12) {
            Button {
                Task { await self.store.refresh() }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(self.store.isRefreshing)

            // SettingsLink opens the app's `Settings` scene (macOS 14+). It implicitly carries the
            // standard ⌘, accelerator, set explicitly here to match the menu's other shortcuts.
            SettingsLink {
                Label("Settings", systemImage: "gearshape")
            }
            .keyboardShortcut(",", modifiers: .command)

            Spacer(minLength: 0)

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("Quit", systemImage: "power")
            }
            .keyboardShortcut("q", modifiers: .command)
        }
        .labelStyle(.titleAndIcon)
        .font(.callout)
        .buttonStyle(.borderless)
    }
}

#if DEBUG
#Preview("Gauge menu content") {
    GaugeMenuContent(store: GaugeStore())
}
#endif
