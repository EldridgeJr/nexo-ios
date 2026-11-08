# Nexo Backend

Cloudflare Worker behind the Nexo app: accounts, alerts, push, and the Claude/Finnhub proxies.

## What it does

- **Auth:** verifies Sign in with Apple identity tokens (`POST /auth/apple`) and issues
  Nexo session tokens (HS256, 90 days). Every other app endpoint requires one.
- **REST API** for the iOS app: alert CRUD and device registration, all scoped to the signed-in user.
- **Proxies:** `/ai/messages` (Claude; model pinned server-side, `max_tokens` capped,
  `AI_DAILY_LIMIT` requests per user per day) and `/finnhub/*` (allow-listed endpoints, edge-cached).
- **Cron evaluator** runs every minute during US market hours. Fetches Yahoo quotes + options chains + Finnhub earnings, checks active alerts, marks triggered, and pushes to the **alert owner's** devices only (dead tokens are pruned).
- **D1 storage** for users, alerts, devices and AI usage counters.

## One-time setup

### 1. Install + auth

```bash
cd backend
npm install
npx wrangler login    # opens browser, log into Cloudflare
```

### 2. Create the D1 database

```bash
npx wrangler d1 create nexo
```

Copy the `database_id` it prints into `wrangler.toml` under `[[d1_databases]]`.

### 3. Apply schema (local + remote)

Fresh database:

```bash
npm run schema:apply           # local dev DB
npm run schema:apply-remote    # production DB
```

Existing single-user database (before accounts existed): run the migration **once** instead:

```bash
npm run migrate:remote          # 0001: accounts (users, user_id columns, AI usage)
npm run migrate:0002:remote     # 0002: removes old "Chancen Score" alerts
```

Each migration runs exactly once; running one a second time fails with "duplicate column".

Old alerts and devices have no owner after the migration. The **first account that signs in**
afterwards inherits them, so deploy and sign in with your own Apple ID right away.

### 4. Set secrets

```bash
# Signs user session tokens. Generate with: openssl rand -base64 48
npx wrangler secret put SESSION_SECRET

# Guards /admin/* only. Generate a different random value; never put it in the app.
npx wrangler secret put ADMIN_SECRET

# API keys that used to be compiled into the app:
npx wrangler secret put FINNHUB_API_KEY
npx wrangler secret put ANTHROPIC_API_KEY

# The old SHARED_SECRET is no longer used:
npx wrangler secret delete SHARED_SECRET
```

Non-secret settings (`APPLE_BUNDLE_ID`, `ANTHROPIC_MODEL`, `AI_DAILY_LIMIT`) are in
`wrangler.toml` under `[vars]`.

The four `APNS_*` secrets stay unset until the Apple Developer account is approved
and an APNs Auth Key (.p8) is generated. Until then, `sendPush()` logs and returns.

### 5. Deploy

```bash
npm run deploy
```

The output prints the Worker URL, something like
`https://nexo.<your-subdomain>.workers.dev`. It goes into
`Nexo/Sources/Services/AppConfig.swift` as `backendURL`.

## Once Apple Developer is approved

In the Apple Developer portal:

1. **Identifiers → App IDs**: confirm `com.eldridge.nexo` exists and check the
   "Push Notifications" and "Sign in with Apple" capabilities.
2. **Keys → +**: create a new Key with "Apple Push Notifications service (APNs)"
   enabled. Download the `.p8` file. Note the **Key ID** (10 chars) and your
   **Team ID** (top right of the portal).

Then back in the backend folder:

```bash
npx wrangler secret put APNS_KEY_ID         # 10-char Key ID
npx wrangler secret put APNS_TEAM_ID        # 10-char Team ID
npx wrangler secret put APNS_BUNDLE_ID      # com.eldridge.nexo
# Paste the FULL contents of the .p8 file (including BEGIN/END lines):
npx wrangler secret put APNS_PRIVATE_KEY
```

Redeploy:

```bash
npm run deploy
```

## Local dev

```bash
npm run dev        # local Worker on http://localhost:8787
npm run tail       # stream production logs
npm run typecheck  # tsc --noEmit
```

## Endpoints

App endpoints require `Authorization: Bearer <session token>` from `/auth/apple`.
Admin endpoints require `Authorization: Bearer <ADMIN_SECRET>`.

| Method | Path | Auth | Body | Returns |
|---|---|---|---|---|
| GET | `/` | – | – | health check |
| POST | `/auth/apple` | – | `{identityToken}` | `{token, userId, isNew}` |
| GET | `/me` | session | – | `{userId, aiRequestsToday, aiDailyLimit}` |
| DELETE | `/account` | session | – | 204, deletes user + alerts + devices + usage |
| POST | `/devices/register` | session | `{token, environment: "sandbox"\|"production"}` | `{ok}` |
| POST | `/devices/unregister` | session | `{token}` | `{ok}` |
| GET | `/alerts` | session | – | the user's `Alert[]` |
| POST | `/alerts` | session | `{type, symbol, direction?, threshold?, days_before?, note?}` | new `Alert` |
| PATCH | `/alerts/:id` | session | partial fields | updated `Alert` (404 if not yours) |
| DELETE | `/alerts/:id` | session | – | 204 |
| POST | `/ai/messages` | session | `{system, messages, max_tokens}` | `{content:[{type:"text",text}]}`, 429 over the daily limit |
| GET | `/finnhub/<path>` | session | query string | Finnhub JSON (allow-listed paths only) |
| POST | `/admin/test-push` | admin | `{userId?}` | `{sent, failures}` |
| POST | `/admin/run-eval` | admin | – | `{ok}` |
