import CodexBarCore
import Foundation
import Observation

/// Central observable state container for Gauge.
///
/// Owns the list of discovered accounts, their fetched cards, the current
/// selection, and user-facing settings. All `@Observable` state lives on the
/// main actor; the heavier fetch work runs off the main actor inside
/// ``refresh()`` and only the resulting `Sendable` values are hopped back to
/// `self` for assignment.
///
/// The store delegates the actual work to three collaborators (implemented in
/// sibling files):
/// - ``GaugeDiscovery`` — enumerates available accounts.
/// - ``GaugeFetcher`` — fetches a single account's card.
/// - ``GaugeHistorySampler`` — records each refreshed card's cost into history.
@MainActor
@Observable
final class GaugeStore {
    // MARK: - Observable state

    /// All accounts discovered on the most recent refresh.
    private(set) var accounts: [GaugeAccount] = []

    /// Fetched cards keyed by ``GaugeAccount/id``.
    private(set) var cards: [String: GaugeCard] = [:]

    /// The currently selected account, if any.
    var selectedAccountID: String?

    /// `true` while a refresh is in flight.
    private(set) var isRefreshing: Bool = false

    /// Timestamp of the last completed refresh.
    private(set) var lastRefresh: Date?

    // MARK: - Settings (persisted)

    /// What the menu-bar title shows.
    var menuBarMetric: GaugeMenuBarMetric {
        didSet { self.defaults.set(self.menuBarMetric.rawValue, forKey: Keys.menuBarMetric) }
    }

    /// Whether bars display "used" rather than "left".
    var showUsed: Bool {
        didSet { self.defaults.set(self.showUsed, forKey: Keys.showUsed) }
    }

    /// How many days of cost history to load.
    var historyDays: Int {
        didSet { self.defaults.set(self.historyDays, forKey: Keys.historyDays) }
    }

    /// Auto-refresh interval, in seconds.
    var refreshSeconds: Int {
        didSet {
            self.defaults.set(self.refreshSeconds, forKey: Keys.refreshSeconds)
            // Re-arm the timer with the new cadence if we're already running.
            if self.timerBox.isActive {
                self.scheduleTimer()
            }
        }
    }

    // MARK: - Derived

    /// The card for the currently selected account, if available.
    var selectedCard: GaugeCard? {
        guard let id = self.selectedAccountID else { return nil }
        return self.cards[id]
    }

    // MARK: - Collaborators

    private let browserDetection: BrowserDetection
    private let discovery: GaugeDiscovery

    // MARK: - Private

    private let defaults: UserDefaults
    /// Holds the repeating refresh timer in a nonisolated box so ``deinit`` can
    /// invalidate it without touching main-actor-isolated state.
    private let timerBox = TimerBox()
    /// Guards against overlapping refreshes from the timer + manual triggers.
    private var refreshTask: Task<Void, Never>?

    private enum Keys {
        static let menuBarMetric = "gauge.menuBarMetric"
        static let showUsed = "gauge.showUsed"
        static let historyDays = "gauge.historyDays"
        static let refreshSeconds = "gauge.refreshSeconds"
    }

    private enum Defaults {
        static let menuBarMetric: GaugeMenuBarMetric = .sessionLeft
        static let showUsed = false
        static let historyDays = 30
        static let refreshSeconds = 300
    }

    // MARK: - Init

    init(
        browserDetection: BrowserDetection = BrowserDetection(),
        discovery: GaugeDiscovery? = nil,
        defaults: UserDefaults = .standard)
    {
        self.browserDetection = browserDetection
        self.discovery = discovery ?? GaugeDiscovery(browserDetection: browserDetection)
        self.defaults = defaults

        // Load persisted settings, falling back to defaults.
        self.menuBarMetric =
            (defaults.string(forKey: Keys.menuBarMetric).flatMap(GaugeMenuBarMetric.init(rawValue:)))
            ?? Defaults.menuBarMetric
        self.showUsed =
            defaults.object(forKey: Keys.showUsed) == nil
                ? Defaults.showUsed
                : defaults.bool(forKey: Keys.showUsed)
        let storedHistoryDays = defaults.integer(forKey: Keys.historyDays)
        self.historyDays = storedHistoryDays > 0 ? storedHistoryDays : Defaults.historyDays
        let storedRefresh = defaults.integer(forKey: Keys.refreshSeconds)
        self.refreshSeconds = storedRefresh > 0 ? storedRefresh : Defaults.refreshSeconds
    }

    deinit {
        self.timerBox.invalidate()
    }

    // MARK: - Lifecycle

    /// Kicks off the initial discover + refresh and arms the periodic refresh timer.
    ///
    /// Safe to call multiple times; the timer is re-armed each call.
    func start() {
        self.configureCacheNamespace()
        self.configureKeychainPromptPolicy()
        self.scheduleTimer()
        self.triggerRefresh()
    }

    /// Gives Gauge its own keychain-cache namespace instead of sharing CodexBar's.
    ///
    /// `CodexBarCore` caches the resolved Claude OAuth token (and cookies) in a generic-password
    /// keychain item under the service `com.steipete.codexbar.cache` (label "CodexBar Cache"). If
    /// CodexBar itself ever ran on this machine, that entry exists with an ACL trusting *CodexBar* —
    /// so when Gauge reads the same service macOS shows a "Gauge wants to use … CodexBar Cache"
    /// password prompt on every refresh. Pointing Gauge at a private service name means its cache
    /// starts empty and every entry it writes is owned by Gauge, so reads never prompt. The very first
    /// fetch falls through to the real `Claude Code-credentials` item (granted once via "Always Allow")
    /// and re-populates Gauge's own cache. Must run before the first fetch.
    private func configureCacheNamespace() {
        KeychainCacheStore.setCacheServiceName("com.gnijo.gauge.cache")
    }

    /// Gauge is a single-purpose Claude app, so it should be *willing* to ask for the one-time
    /// Keychain grant on the "Claude Code-credentials" item (the Claude CLI's OAuth store).
    ///
    /// CodexBarCore defaults this preference to `.onlyOnUserAction`, which suppresses the macOS prompt
    /// during the automatic (background) refresh that runs at launch — leaving usage bars permanently
    /// empty until the user happens to trigger a user-initiated fetch. Setting `.always` lets the very
    /// first fetch surface the grant. Once the user clicks "Always Allow", macOS remembers it and no
    /// further prompts appear. Key/value mirror `ClaudeOAuthKeychainPromptPreference`.
    private func configureKeychainPromptPolicy() {
        self.defaults.set("always", forKey: "claudeOAuthKeychainPromptMode")
    }

    /// Selects an account by id.
    func select(_ id: String) {
        self.selectedAccountID = id
    }

    /// Refreshes accounts and their cards.
    ///
    /// Discovers accounts, fetches every account's card concurrently, records
    /// each card into history, then commits results back to the main actor.
    /// Errors from individual fetches are captured into per-card
    /// ``GaugeCard/error`` rather than thrown.
    func refresh() async {
        guard !self.isRefreshing else { return }
        self.isRefreshing = true
        defer { self.isRefreshing = false }

        // Capture Sendable collaborators for the off-actor work.
        let discovery = self.discovery
        let browserDetection = self.browserDetection
        let historyDays = self.historyDays
        let now = Date()

        // Discovery performs blocking disk I/O (browser cookie databases, cached
        // credential files, on-disk manual tokens). `GaugeDiscovery.discover()` is
        // async but never actually suspends, so awaiting it directly would run all
        // of that work on the MainActor and block the UI on every refresh. Run it
        // off the main actor instead.
        let discovered = await Task.detached(priority: .utility) {
            await discovery.discover()
        }.value

        // Fetch all cards concurrently.
        let fetched: [GaugeCard] = await withTaskGroup(of: GaugeCard.self) { group in
            for account in discovered {
                group.addTask {
                    let card = await GaugeFetcher.fetch(
                        account: account,
                        browserDetection: browserDetection,
                        historyDays: historyDays,
                        now: now)
                    GaugeHistorySampler.record(card: card, now: now)
                    return card
                }
            }

            var results: [GaugeCard] = []
            results.reserveCapacity(discovered.count)
            for await card in group {
                results.append(card)
            }
            return results
        }

        // Commit results (already on the main actor).
        self.accounts = discovered
        var cardsByID: [String: GaugeCard] = [:]
        cardsByID.reserveCapacity(fetched.count)
        for card in fetched {
            cardsByID[card.accountID] = card
        }
        self.cards = cardsByID

        // Keep a valid selection: preserve if still present, else pick the first.
        if let current = self.selectedAccountID, cardsByID[current] == nil {
            self.selectedAccountID = discovered.first?.id
        } else if self.selectedAccountID == nil {
            self.selectedAccountID = discovered.first?.id
        }

        self.lastRefresh = Date()
    }

    // MARK: - Internals

    /// Starts a refresh unless one is already running, de-duplicating triggers.
    private func triggerRefresh() {
        guard self.refreshTask == nil else { return }
        self.refreshTask = Task { [weak self] in
            await self?.refresh()
            self?.refreshTask = nil
        }
    }

    /// (Re)arms the periodic refresh timer using the current ``refreshSeconds``.
    private func scheduleTimer() {
        let interval = TimeInterval(max(self.refreshSeconds, 1))
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            // Timer fires on the main run loop; hop to the main actor explicitly.
            Task { @MainActor [weak self] in
                self?.triggerRefresh()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timerBox.replace(with: timer)
    }
}

/// A nonisolated, `Sendable` holder for the repeating refresh `Timer`.
///
/// `GaugeStore` is `@MainActor`-isolated, but `deinit` runs in a nonisolated
/// context and therefore cannot touch isolated stored properties. Keeping the
/// timer in this separate reference type lets the store invalidate it from
/// `deinit` while every mutation still happens on the main run loop.
private final class TimerBox: @unchecked Sendable {
    private var timer: Timer?

    /// `true` once a timer has been installed and not yet invalidated.
    var isActive: Bool {
        self.timer != nil
    }

    /// Invalidates any existing timer and stores `timer` in its place.
    func replace(with timer: Timer) {
        self.timer?.invalidate()
        self.timer = timer
    }

    /// Invalidates and clears the held timer, if any.
    func invalidate() {
        self.timer?.invalidate()
        self.timer = nil
    }
}
