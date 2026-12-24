# Nexo

Real-time options-trading terminal for iOS with live watchlists and alerts, AI market briefings, and shareable P&L cards.

![Nexo](Nexo%20App%20Logo%20Transparent.png)

## Features

- **Live watchlists:** real-time quotes for indices, stocks, and options
- **Alerts:** price/level alerts evaluated server-side every minute during US market hours, delivered via push notification
- **AI market briefings:** Claude-powered analyses of tickers and market conditions (per-user daily limit)
- **P&L share cards:** polished, shareable cards for closed trades
- **Home-screen widgets** (`NexoWidgets`)

## Stack

| Part | Tech |
| --- | --- |
| iOS app | Swift, SwiftUI |
| Backend | Cloudflare Workers, D1 (SQLite), APNs |
| Market data | Yahoo Finance, Finnhub |
| AI | Claude API (Anthropic) |
| Project generation | [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`project.yml`) |

## Getting started

### iOS app

1. Put your Apple team ID into `Config/Local.xcconfig` (git-ignored), so it survives regenerating:

   ```
   DEVELOPMENT_TEAM = ABCDE12345
   ```

2. Generate the Xcode project (it is not checked in):

   ```bash
   xcodegen generate
   ```

3. Open `Nexo.xcodeproj` and run.

No API keys live in the app. Users sign in with Apple; Claude and Finnhub calls go
through the backend, which holds the keys. The backend URL is in
`Nexo/Sources/Services/AppConfig.swift`. (An old `Nexo/Sources/Secrets.swift` is
excluded from the build in `project.yml` and can be deleted.)

### Backend

The API, alert evaluator and push service live in [`backend/`](backend/README.md),
a Cloudflare Worker with its own setup guide (D1 database, secrets via
`wrangler secret put`, cron triggers, multi-user migration).

## Accounts and data

| Data | Where it lives |
| --- | --- |
| Account (Sign in with Apple ID) | backend `users` table |
| Alerts, push device tokens | backend, scoped per user |
| Trades, imported IBKR statements, watchlist, avatar, name | locally on the device |

Accounts can be deleted in-app (Settings → Konto löschen), which removes all server-side data.

## Repo layout

```
Nexo/                          # iOS app source (screens, stores, services, theme)
NexoTests/                     # unit tests (invented data only)
NexoWidgets/                   # WidgetKit extension
backend/                       # Cloudflare Worker: alert API + cron evaluator + APNs
design_handoff_pnl_share_card/ # design exploration for the P&L share card
project.yml                    # XcodeGen project definition
```
