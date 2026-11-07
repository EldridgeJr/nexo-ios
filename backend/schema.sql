-- Nexo D1 schema (fresh install). Multi-user: every alert and device belongs to a user.
-- Existing single-user databases: apply migrations/0001_multi_user.sql instead.

CREATE TABLE IF NOT EXISTS users (
    id          TEXT    PRIMARY KEY,            -- random UUID, our own ID
    apple_sub   TEXT    UNIQUE NOT NULL,        -- stable Sign in with Apple user identifier
    created_at  INTEGER NOT NULL,
    last_seen   INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS devices (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    token       TEXT    UNIQUE NOT NULL,
    user_id     TEXT,
    environment TEXT    NOT NULL DEFAULT 'sandbox' CHECK(environment IN ('sandbox', 'production')),
    created_at  INTEGER NOT NULL,
    last_seen   INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS alerts (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id         TEXT,
    type            TEXT    NOT NULL CHECK(type IN ('price', 'uoa', 'earnings', 'score')),
    symbol          TEXT    NOT NULL,
    direction       TEXT    CHECK(direction IN ('above', 'below') OR direction IS NULL),
    threshold       REAL,
    days_before     INTEGER,
    status          TEXT    NOT NULL DEFAULT 'active' CHECK(status IN ('active', 'triggered', 'disabled')),
    created_at      INTEGER NOT NULL,
    triggered_at    INTEGER,
    triggered_value REAL,
    last_checked    INTEGER,
    note            TEXT
);

-- Per-user daily counter for the Claude proxy.
CREATE TABLE IF NOT EXISTS ai_usage (
    user_id     TEXT    NOT NULL,
    day         TEXT    NOT NULL,               -- YYYY-MM-DD (UTC)
    count       INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (user_id, day)
);

CREATE INDEX IF NOT EXISTS idx_alerts_status_symbol ON alerts(status, symbol);
CREATE INDEX IF NOT EXISTS idx_alerts_status        ON alerts(status);
CREATE INDEX IF NOT EXISTS idx_alerts_user          ON alerts(user_id);
CREATE INDEX IF NOT EXISTS idx_devices_user         ON devices(user_id);
