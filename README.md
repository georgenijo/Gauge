# Gauge — a minimal Claude-only menu bar app

Gauge is a minimal, single-purpose macOS menu bar app: it shows **only Claude**
usage, reusing the `CodexBarCore` library for all data fetching.
No 55-provider machinery, no widget, no CLI, no Sparkle/hotkeys/particles — just the
Claude card you wanted, in a clean SwiftUI `MenuBarExtra`.

It is a new `Gauge` executable target in this package; it **does not modify** any
existing CodexBar code. `CodexBarCore` is used as a library.

## What it shows

Per discovered Claude account, one card (mirrors CodexBar's Claude card):

- Header: account email · plan (Max/Pro/…) · org · "Updated Xm ago"
- Bars: **Session** (5h), **Weekly** (7d), **Sonnet**, **Daily Routines**, **Extra usage**
  — each with % left/used, "X% in reserve", reset time, and pace ("Lasts until reset" /
  "Runs out in …").
- Cost block (from local logs, no auth): Today $, 30d $, 30d tokens, latest tokens,
  a daily cost bar chart, "Top model", and the "Estimated from local Claude logs" note.
- Multi-account: a switcher appears when more than one account is found.

Menu-bar text default: **Session % left** (change in Settings → Session/Weekly/Both/Icon).

## Data sources (same as CodexBar)

1. **Live bars** — Anthropic API (OAuth `/api/oauth/usage` or claude.ai web). Current
   snapshot only; needs the Keychain/cookie grant.
2. **Cost chart / tokens** — scans your local `~/.claude/projects/**/*.jsonl` logs and
   prices them. **Auth-free and fully retroactive** (rebuilds 30 days on first launch).
3. **Subscription Utilization history** — *deferred to v1.1*. Gauge starts sampling on
   day one to `~/Library/Application Support/Gauge/usage-history.jsonl`, so the chart will
   have data when the view is added. (Anthropic has no historical-utilization API; this is
   the one thing that can only accrue while the app runs.)

## First launch (permission grant)

Gauge surfaces your local Claude CLI account and, on the first fetch, reads the
`Claude Code-credentials` Keychain item. macOS shows **"Gauge wants to use Claude
Code-credentials"** → click **Always Allow** once. After that:

- the live bars populate, and
- macOS remembers the grant (no more prompts).

If you Deny, the card still shows the **cost chart** (local logs need no grant); the bars
show a sign-in hint. If the prompt ever disappears, click the menu-bar icon or press ⌘R to
re-trigger it.

Gauge sets its Claude Keychain prompt mode to `always` (so an automatic refresh is allowed
to ask); CodexBar defaults this to "only on user action".

## Build / run

```bash
# debug build
swift build --product Gauge
# tests (offline: mapping + formatting, no network/keychain)
swift test --filter GaugeTests

# release + app bundle (what was launched for you)
swift build -c release --product Gauge
# (Gauge.app is assembled from .build/release/Gauge with Contents/Info.plist:
#  bundle id com.gnijo.gauge, LSUIElement=true so there's no Dock icon, macOS 14+)
codesign --force --deep --sign - Gauge.app   # ad-hoc; fine for local use
open -n ./Gauge.app
```

`Gauge.app/` is a build artifact and is git-ignored. Rebuild it from the release binary
any time with the steps above.

## Files (`Sources/Gauge/`)

| File | Role |
|---|---|
| `GaugeModels.swift` | The fixed type contract (`GaugeCard`/`GaugeBar`/`GaugeCost`/…) |
| `GaugeApp.swift` | `@main`, `MenuBarExtra`, menu-bar label, Settings scene; starts the store in `init` |
| `Store.swift` | `@MainActor @Observable` state: accounts, cards, refresh timer, settings |
| `Discovery.swift` | Enumerates accounts (OAuth always offered + browser sessions + manual tokens) |
| `Fetch.swift` | Maps `CodexBarCore` snapshots → `GaugeCard` (pure `mapBars`/`mapCost` are tested) |
| `Sampler.swift` | Appends usage % to history JSONL each refresh (for the v1.1 chart) |
| `Formatting.swift` | %/reset/$/token/"updated ago" strings |
| `CardView.swift` / `BarRowView.swift` / `ProgressBarView.swift` / `CostChartView.swift` | The card UI |
| `MenuContentView.swift` | Dropdown body + account switcher + Refresh/Settings/Quit |
| `SettingsView.swift` | Menu-bar metric, show used/left, history days, add manual token |

## Known caveats / next steps

- **Manual tokens** are stored unencrypted at `~/Library/Application Support/Gauge/accounts.json`.
  Fine for a local tool; move to Keychain if you ever share builds.
- **Subscription Utilization chart** not yet rendered (sampler is running; add the view in v1.1).
- `ProgressBarView.swift` defines an unused `GaugeProgressBar` (BarRowView uses its own track).
  Harmless; wire it in or delete later.
- No app icon yet (uses the SF `gauge.medium` glyph in the bar). Add `Resources/` + an
  `.icns` if you want a custom one.
- Trimming `CodexBarCore` itself (it still carries all 55 providers) is a separate, optional
  pass — Gauge only links what it uses, so the bloat costs compile time, not runtime surface.
