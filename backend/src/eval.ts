import { Env, Alert, Device } from './types';
import { quotes, optionsChain, YahooContract } from './data/yahoo';
import { earningsCalendar } from './data/finnhub';
import { sendPush, DeadDeviceTokenError } from './apns';

/// Cron entrypoint. Pulls active alerts, fetches the data each one needs,
/// evaluates conditions, marks triggered + queues APNs pushes.
export async function runEvaluation(env: Env): Promise<void> {
    const { results: alerts } = await env.DB.prepare(
        `SELECT * FROM alerts WHERE status = 'active'`
    ).all<Alert>();
    if (!alerts || alerts.length === 0) return;

    const symbols = Array.from(new Set(alerts.map((a) => a.symbol)));

    // Bulk-fetch quotes once for all alerts.
    let quoteMap = new Map<string, { price: number; state: string | undefined }>();
    try {
        const qs = await quotes(symbols);
        for (const q of qs) {
            if (q.regularMarketPrice != null) {
                quoteMap.set(q.symbol, { price: q.regularMarketPrice, state: q.marketState });
            }
        }
    } catch (err) {
        console.error('quotes fetch failed', err);
    }

    // Earnings calendar for the next 30 days (covers earnings reminders).
    const today = new Date();
    const in30 = new Date(today.getTime() + 30 * 86400 * 1000);
    let earningsBySymbol = new Map<string, string>();
    if (alerts.some((a) => a.type === 'earnings')) {
        try {
            const events = await earningsCalendar(
                env.FINNHUB_API_KEY,
                today.toISOString().slice(0, 10),
                in30.toISOString().slice(0, 10)
            );
            for (const e of events) {
                if (!earningsBySymbol.has(e.symbol) || e.date < earningsBySymbol.get(e.symbol)!) {
                    earningsBySymbol.set(e.symbol, e.date);
                }
            }
        } catch (err) {
            console.error('earnings fetch failed', err);
        }
    }

    const now = Math.floor(Date.now() / 1000);
    const triggered: { alert: Alert; value: number; title: string; body: string }[] = [];

    for (const alert of alerts) {
        try {
            const result = await evaluateAlert(alert, env, quoteMap, earningsBySymbol);
            await env.DB.prepare('UPDATE alerts SET last_checked = ? WHERE id = ?')
                .bind(now, alert.id).run();
            if (result) {
                triggered.push({ alert, value: result.value, title: result.title, body: result.body });
            }
        } catch (err) {
            console.error(`alert ${alert.id} eval failed`, err);
        }
    }

    if (triggered.length === 0) return;

    // Mark triggered + push to the alert owner's devices only.
    const devicesByUser = new Map<string, Device[]>();
    for (const t of triggered) {
        await env.DB.prepare(`
            UPDATE alerts
            SET status = 'triggered', triggered_at = ?, triggered_value = ?
            WHERE id = ?
        `).bind(now, t.value, t.alert.id).run();

        if (!t.alert.user_id) continue; // legacy row nobody has claimed yet
        let devices = devicesByUser.get(t.alert.user_id);
        if (!devices) {
            devices = await devicesForUser(env, t.alert.user_id);
            devicesByUser.set(t.alert.user_id, devices);
        }
        for (const device of devices) {
            try {
                await sendPush(env, device, t.title, t.body, {
                    alertId: t.alert.id,
                    symbol: t.alert.symbol,
                    type: t.alert.type,
                });
            } catch (err) {
                if (err instanceof DeadDeviceTokenError) {
                    await env.DB.prepare('DELETE FROM devices WHERE token = ?').bind(device.token).run();
                }
                console.error(`apns push failed for alert ${t.alert.id}`, err);
            }
        }
    }
}

export async function devicesForUser(env: Env, userId: string): Promise<Device[]> {
    const { results } = await env.DB.prepare('SELECT token, environment FROM devices WHERE user_id = ?')
        .bind(userId)
        .all<Device>();
    return results ?? [];
}

interface EvalResult { value: number; title: string; body: string }

async function evaluateAlert(
    alert: Alert,
    env: Env,
    quoteMap: Map<string, { price: number; state: string | undefined }>,
    earningsBySymbol: Map<string, string>
): Promise<EvalResult | null> {
    switch (alert.type) {
        case 'price':
            return evalPrice(alert, quoteMap);
        case 'uoa':
            return await evalUOA(alert);
        case 'earnings':
            return evalEarnings(alert, earningsBySymbol);
        case 'score':
            // Chancen score lives in iOS (computed there); v1 backend does not re-compute it.
            // The iOS app POSTs a manual trigger when score crosses threshold; here we only
            // evaluate if a fresh quote already pushed score implicitly.
            return null;
    }
}

function evalPrice(
    alert: Alert,
    quoteMap: Map<string, { price: number; state: string | undefined }>
): EvalResult | null {
    const q = quoteMap.get(alert.symbol);
    if (!q || alert.threshold == null || !alert.direction) return null;
    const triggers =
        (alert.direction === 'above' && q.price >= alert.threshold) ||
        (alert.direction === 'below' && q.price <= alert.threshold);
    if (!triggers) return null;
    const arrow = alert.direction === 'above' ? '↑' : '↓';
    return {
        value: q.price,
        title: `${alert.symbol} ${arrow} $${alert.threshold.toFixed(2)}`,
        body: `Aktueller Kurs $${q.price.toFixed(2)}.`,
    };
}

async function evalUOA(alert: Alert): Promise<EvalResult | null> {
    const chain = await optionsChain(alert.symbol);
    if (!chain) return null;
    const all: { isCall: boolean; c: YahooContract }[] = [
        ...chain.calls.map((c) => ({ isCall: true, c })),
        ...chain.puts.map((c) => ({ isCall: false, c })),
    ];
    const minVolume = 500;
    const minRatio = 3;
    const candidates = all
        .map(({ isCall, c }) => {
            const vol = c.volume ?? 0;
            const oi = c.openInterest ?? 0;
            const ratio = oi > 0 ? vol / oi : 0;
            return { isCall, c, vol, oi, ratio };
        })
        .filter((x) => x.vol >= minVolume && x.ratio >= minRatio)
        .sort((a, b) => b.ratio - a.ratio);
    const top = candidates[0];
    if (!top) return null;
    return {
        value: top.ratio,
        title: `${alert.symbol} UOA aktiv`,
        body: `${top.isCall ? 'Call' : 'Put'} $${top.c.strike} mit ${Math.round(top.ratio)}× OI (${top.vol} Kontrakte).`,
    };
}

function evalEarnings(
    alert: Alert,
    earningsBySymbol: Map<string, string>
): EvalResult | null {
    const date = earningsBySymbol.get(alert.symbol);
    if (!date) return null;
    const target = new Date(date + 'T00:00:00Z');
    const now = new Date();
    const days = Math.ceil((target.getTime() - now.getTime()) / 86400000);
    const window = alert.days_before ?? 3;
    if (days < 0 || days > window) return null;
    return {
        value: days,
        title: `${alert.symbol} Earnings in ${days}T`,
        body: `Bericht am ${date}. Optionspositionen prüfen.`,
    };
}
