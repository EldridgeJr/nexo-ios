export type AlertType = 'price' | 'uoa' | 'earnings' | 'score';
export type AlertDirection = 'above' | 'below';
export type AlertStatus = 'active' | 'triggered' | 'disabled';

export interface Alert {
    id: number;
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

export interface DeviceRegisterBody {
    token: string;
}

export interface Env {
    DB: D1Database;
    SHARED_SECRET: string;
    FINNHUB_API_KEY: string;
    APNS_KEY_ID?: string;
    APNS_TEAM_ID?: string;
    APNS_BUNDLE_ID?: string;
    APNS_PRIVATE_KEY?: string;
    /// "api.sandbox.push.apple.com" for Xcode dev builds, "api.push.apple.com" for App Store.
    /// Defaults to sandbox if unset (matches the current `aps-environment: development`).
    APNS_HOST?: string;
}
