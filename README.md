# Nexo

Real-time options-trading terminal for iOS with live watchlists and alerts, AI market briefings, and shareable P&L cards.

![Nexo](Nexo%20App%20Logo%20Transparent.png)

## Features

- **Live watchlists:** real-time quotes for indices, stocks, and options
- **Alerts:** price/level alerts evaluated server-side every minute during US market hours, delivered via push notification
- **AI market briefings:** Claude-powered analyses of tickers and market conditions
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

1. Generate the Xcode project (it is not checked in):

   ```bash
   xcodegen generate
   ```

2. Create `Nexo/Sources/Secrets.swift` (git-ignored) with your own keys:

   ```swift
   import Foundation

   enum Secrets {
       static let finnhubAPIKey = "<your Finnhub API key>"
       static let anthropicAPIKey = "<your Anthropic API key>"
   }
   ```

3. Open `Nexo.xcodeproj` and run.

### Backend

The alert evaluator and push-notification service live in [`backend/`](backend/README.md), a Cloudflare Worker with its own setup guide (D1 database, secrets via `wrangler secret put`, cron triggers).

## Repo layout

```
Nexo/                          # iOS app source (screens, stores, services, theme)
NexoWidgets/                   # WidgetKit extension
backend/                       # Cloudflare Worker: alert API + cron evaluator + APNs
design_handoff_pnl_share_card/ # design exploration for the P&L share card
project.yml                    # XcodeGen project definition
```
