/// Finnhub helpers used by the cron evaluator.

const BASE = 'https://finnhub.io/api/v1';

export interface EarningsEvent {
    symbol: string;
    date: string; // YYYY-MM-DD
    hour?: string;
}

export async function earningsCalendar(
    apiKey: string,
    fromISO: string,
    toISO: string
): Promise<EarningsEvent[]> {
    const url = `${BASE}/calendar/earnings?from=${fromISO}&to=${toISO}&token=${encodeURIComponent(apiKey)}`;
    const resp = await fetch(url);
    if (!resp.ok) throw new Error(`finnhub earnings ${resp.status}`);
    const data = await resp.json<{ earningsCalendar?: EarningsEvent[] }>();
    return data.earningsCalendar ?? [];
}
