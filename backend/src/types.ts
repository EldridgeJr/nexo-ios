export type AlertType = 'price' | 'uoa' | 'earnings';
export const ALERT_TYPES: readonly AlertType[] = ['price', 'uoa', 'earnings'];
export type AlertDirection = 'above' | 'below';
export type AlertStatus = 'active' | 'triggered' | 'disabled';

export interface Alert {
    id: number;
    user_id: string;
    type: AlertType;
    symbol: string;
    direction: AlertDirection | null;
    threshold: number | null;
    days_before: number | null;       // earnings reminder window
    status: AlertStatus;
    created_at: number;
    triggered_at: number | null;
    triggered_value: number | null;
    last_checked: number | null;
    note: string | null;
}

export interface CreateAlertBody {
    type: AlertType;
    symbol: string;
    direction?: AlertDirection;
    threshold?: number;
    days_before?: number;
    note?: string;
}

export interface UpdateAlertBody {
    status?: AlertStatus;
    threshold?: number;
    direction?: AlertDirection;
    days_before?: number;
    note?: string;
}

export type ApnsEnvironment = 'sandbox' | 'production';

export interface DeviceRegisterBody {
    token: string;
    /// Debug builds talk to the APNs sandbox, TestFlight/App Store builds to production.
    environment?: ApnsEnvironment;
}

export interface AppleAuthBody {
    identityToken: string;
}

export interface Device {
    token: string;
    environment: ApnsEnvironment;
}

export interface Env {
    DB: D1Database;
    /// Signs Nexo session tokens. Long random string, set via `wrangler secret put`.
    SESSION_SECRET: string;
    /// Guards /admin/* endpoints only. Never shipped in the app.
    ADMIN_SECRET: string;
    FINNHUB_API_KEY: string;
    ANTHROPIC_API_KEY: string;
    /// Sign in with Apple audience = the app's bundle ID (wrangler.toml [vars]).
    APPLE_BUNDLE_ID: string;
    /// Claude model used for all AI requests (wrangler.toml [vars]).
    ANTHROPIC_MODEL: string;
    /// Max AI requests per user per UTC day (wrangler.toml [vars]).
    AI_DAILY_LIMIT: string;
    APNS_KEY_ID?: string;
    APNS_TEAM_ID?: string;
    APNS_BUNDLE_ID?: string;
    APNS_PRIVATE_KEY?: string;
}
