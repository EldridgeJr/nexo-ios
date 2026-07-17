# Nexo Backend

Cloudflare Worker that powers Nexo's alert push notifications.

## What it does

- **REST API** for the iOS app: alert CRUD + device token registration (`/alerts`, `/devices/register`).
- **Cron evaluator** runs every minute during US market hours. Fetches Yahoo quotes + options chains + Finnhub earnings, checks active alerts, marks triggered, sends APNs push to all registered devices.
- **D1 storage** for alerts + device tokens.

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

```bash
npm run schema:apply           # local dev DB
npm run schema:apply-remote    # production DB
```

### 4. Set secrets

```bash
# Shared bearer token between iOS and the Worker. Generate any random string:
npx wrangler secret put SHARED_SECRET

# Reuse the same Finnhub API key the iOS Secrets.swift has:
npx wrangler secret put FINNHUB_API_KEY
```

The four `APNS_*` secrets stay unset until the Apple Developer account is approved
and an APNs Auth Key (.p8) is generated. Until then, `sendPush()` logs and returns.

### 5. Deploy

```bash
npm run deploy
```

The output prints the Worker URL, something like
`https://nexo.<your-subdomain>.workers.dev`. Copy it into `Nexo/Sources/Secrets.swift`
as `nexoBackendURL`.

## Once Apple Developer is approved

In the Apple Developer portal:

1. **Identifiers → App IDs**: confirm `com.eldridge.nexo` exists and check the
   "Push Notifications" capability.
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
npm run dev      # local Worker on http://localhost:8787
npm run tail     # stream production logs
```

## Endpoints

All require `Authorization: Bearer <SHARED_SECRET>`.

| Method | Path | Body | Returns |
|---|---|---|---|
| GET | `/` | – | health check |
| POST | `/devices/register` | `{token}` | `{ok}` |
| GET | `/alerts` | – | `Alert[]` |
| POST | `/alerts` | `{type, symbol, direction?, threshold?, days_before?, note?}` | new `Alert` |
| PATCH | `/alerts/:id` | partial fields | updated `Alert` |
| DELETE | `/alerts/:id` | – | 204 |
