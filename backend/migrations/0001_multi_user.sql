-- Upgrades the original single-user database to multi-user. Run once:
--   npm run migrate:remote
-- Existing alerts/devices keep user_id = NULL until the first account signs in;
-- that first account claims them (see claimLegacyData in src/index.ts).

CREATE TABLE IF NOT EXISTS users (
    id          TEXT    PRIMARY KEY,
    apple_sub   TEXT    UNIQUE NOT NULL,
    created_at  INTEGER NOT NULL,
    last_seen   INTEGER NOT NULL
);

ALTER TABLE devices ADD COLUMN user_id TEXT;
ALTER TABLE devices ADD COLUMN environment TEXT NOT NULL DEFAULT 'sandbox'
    CHECK(environment IN ('sandbox', 'production'));
ALTER TABLE alerts  ADD COLUMN user_id TEXT;

CREATE TABLE IF NOT EXISTS ai_usage (
    user_id     TEXT    NOT NULL,
    day         TEXT    NOT NULL,
    count       INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (user_id, day)
);

CREATE INDEX IF NOT EXISTS idx_alerts_user   ON alerts(user_id);
CREATE INDEX IF NOT EXISTS idx_devices_user  ON devices(user_id);
