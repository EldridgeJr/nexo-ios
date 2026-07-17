-- Nexo D1 schema. Single user, multiple devices possible.

CREATE TABLE IF NOT EXISTS devices (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    token       TEXT    UNIQUE NOT NULL,
    created_at  INTEGER NOT NULL,
    last_seen   INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS alerts (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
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

CREATE INDEX IF NOT EXISTS idx_alerts_status_symbol ON alerts(status, symbol);
CREATE INDEX IF NOT EXISTS idx_alerts_status        ON alerts(status);
