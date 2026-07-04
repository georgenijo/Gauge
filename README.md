<picture><source media="(prefers-color-scheme: dark)" srcset="docs/banner-dark.svg"><img src="docs/banner.svg" alt="gauge — Claude usage in the menu bar" width="100%"></picture>

# Gauge — a minimal Claude-only menu bar app

Gauge is a minimal, single-purpose macOS menu bar app: it shows **only Claude**
usage. No multi-provider machinery, no widget, no CLI, no Sparkle/hotkeys/particles
— just the Claude card, in a clean SwiftUI `MenuBarExtra`.

It is a self-contained Swift package. Data fetching is handled by a vendored copy
of `CodexBarCore` (the library extracted from [CodexBar](https://github.com/steipete/CodexBar));
Gauge links it as a library and adds nothing else.

## What it shows

For the local Claude account, one card:

- Header: account email · plan (Max/Pro/…) · org · "Updated Xm ago"
- Bars: **Session** (5h), **Weekly** (7d), **Sonnet**, **Daily Routines**, **Extra usage**
  — each with % left/used, "X% in reserve", reset time, and pace ("Lasts until reset" /
  "Runs out in …").
- Cost block (from local logs, no auth): Today $, 30d $, 30d tokens, latest tokens,
  a daily cost bar chart, "Top model", and the "Estimated from local Claude logs" note.

Menu-bar text default: **Session % left** (change in Settings → Session/Weekly/Both/Icon).

## Data sources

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
to ask) and uses a private Keychain cache namespace (`com.gnijo.gauge.cache`) so it never
prompts on CodexBar's cache.

## Build / run

```bash
# release build (what ships) — the app
swift build -c release --product Gauge

# assemble Gauge.app + dmg, then tag + publish a GitHub release
./release.sh --dry-run     # build + package only
./release.sh               # publish v<plist version> to origin
```

The release binary is assembled into `Gauge.app` (bundle id `com.gnijo.gauge`,
`LSUIElement=true` so there's no Dock icon, macOS 14+), Developer-ID signed with a
hardened runtime, then **notarized and stapled** so it opens without the "Apple
cannot verify Gauge is free of malware" Gatekeeper warning. `Gauge.app/` and the dmg
are git-ignored build artifacts.

`release.sh` needs a paid Apple Developer account, a one-time setup:

- a **Developer ID Application** certificate in your login keychain. Creating one is
  **Account-Holder-only** (an Admin App Store Connect API key gets a 403), so make it
  via developer.apple.com → Certificates → **+** → *Developer ID Application* (upload a
  CSR from Keychain Access), download the `.cer`, then import it next to its private key
  (`security import …`). Team for this cert: `P2U3P8B923`.
- a stored notary credential profile. An App Store Connect API key works (and *can*
  notarize even though it can't mint the cert):

  ```bash
  xcrun notarytool store-credentials gauge-notary \
    --key <AuthKey_XXXX.p8> --key-id <key-id> --issuer <issuer-id>
  ```

  Override the auto-detected identity / profile with `SIGN_IDENTITY=…` /
  `NOTARY_PROFILE=…` if needed.

> **Debug builds & tests need full Xcode.** The `#Preview` blocks (under `#if DEBUG`)
> use Xcode's `PreviewsMacros` plugin, which Command Line Tools alone don't ship. The
> release build excludes them, so the app builds fine on CLT; `swift build` (debug) and
> `swift test --filter GaugeTests` require `xcode-select` pointed at Xcode.app.

## Files (`Sources/Gauge/`)

| File | Role |
|---|---|
| `GaugeModels.swift` | The fixed type contract (`GaugeCard`/`GaugeBar`/`GaugeCost`/…) |
| `GaugeApp.swift` | `@main`, `MenuBarExtra`, menu-bar label, Settings scene; starts the store in `init` |
| `Store.swift` | `@MainActor @Observable` state: accounts, cards, refresh timer, settings |
| `Discovery.swift` | Single Claude OAuth account (the local Claude CLI login) |
| `Fetch.swift` | Maps `CodexBarCore` snapshots → `GaugeCard` (pure `mapBars`/`mapCost` are tested) |
| `Sampler.swift` | Appends usage % to history JSONL each refresh (for the v1.1 chart) |
| `Formatting.swift` | %/reset/$/token/"updated ago" strings |
| `CardView.swift` / `BarRowView.swift` / `ProgressBarView.swift` / `CostChartView.swift` | The card UI |
| `MenuContentView.swift` | Dropdown body + Refresh/Settings/Quit |
| `SettingsView.swift` | Menu-bar metric, show used/left, history days |

`Sources/CodexBarCore/`, `Sources/CodexBarMacroSupport/`, and `Sources/CodexBarMacros/`
are the vendored data layer Gauge links.

## Known caveats / next steps

- **Subscription Utilization chart** not yet rendered (sampler is running; add the view in v1.1).
- `ProgressBarView.swift` defines an unused `GaugeProgressBar` (BarRowView uses its own track).
  Harmless; wire it in or delete later.
- No app icon yet (uses the SF `gauge.medium` glyph in the bar). Add `Resources/` + an
  `.icns` if you want a custom one.
- `CodexBarCore` is vendored whole — it still carries all of CodexBar's providers. Gauge
  only links what it uses, so the unused code costs compile time, not runtime surface.
  Trimming it to a Claude-only core is an optional later pass.
