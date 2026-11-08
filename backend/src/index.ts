import {
    Env,
    CreateAlertBody,
    UpdateAlertBody,
    DeviceRegisterBody,
    AppleAuthBody,
    Alert,
    Device,
    ALERT_TYPES,
} from './types';
import { runEvaluation } from './eval';
import { sendPush, DeadDeviceTokenError } from './apns';
import { verifyAppleIdentityToken, issueSessionToken, verifySessionToken, safeEqual } from './auth';
import { proxyMessages, AiLimitError, AiInputError } from './ai';
import { proxyFinnhub } from './finnhubProxy';

const json = (data: unknown, status = 200): Response =>
    new Response(JSON.stringify(data), {
        status,
        headers: { 'content-type': 'application/json' },
    });

const error = (message: string, status = 400): Response =>
    json({ error: message }, status);

const nowSeconds = () => Math.floor(Date.now() / 1000);

function bearer(request: Request): string | null {
    const header = request.headers.get('authorization') ?? '';
    return header.match(/^Bearer\s+(.+)$/i)?.[1] ?? null;
}

function isAdmin(request: Request, env: Env): boolean {
    const token = bearer(request);
    return !!token && !!env.ADMIN_SECRET && safeEqual(token, env.ADMIN_SECRET);
}

// MARK: - Auth

async function signInWithApple(request: Request, env: Env): Promise<Response> {
    const body = await request.json<AppleAuthBody>();
    if (!body.identityToken) return error('identityToken is required');

    let identity;
    try {
        identity = await verifyAppleIdentityToken(body.identityToken, env);
    } catch (err) {
        console.warn('apple token rejected', (err as Error).message);
        return error('invalid identity token', 401);
    }

    const now = nowSeconds();
    const existing = await env.DB.prepare('SELECT id FROM users WHERE apple_sub = ?')
        .bind(identity.sub)
        .first<{ id: string }>();

    let userId: string;
    let isNew = false;
    if (existing) {
        userId = existing.id;
        await env.DB.prepare('UPDATE users SET last_seen = ? WHERE id = ?').bind(now, userId).run();
    } else {
        userId = crypto.randomUUID();
        isNew = true;
        const { count } = (await env.DB.prepare('SELECT COUNT(*) AS count FROM users').first<{ count: number }>()) ?? {
            count: 0,
        };
        await env.DB.prepare('INSERT INTO users (id, apple_sub, created_at, last_seen) VALUES (?, ?, ?, ?)')
            .bind(userId, identity.sub, now, now)
            .run();
        if (count === 0) await claimLegacyData(env, userId);
    }

    return json({ token: await issueSessionToken(userId, env), userId, isNew });
}

/// The very first account after the multi-user migration inherits the alerts and devices
/// from the single-user era (user_id IS NULL). Sign in yourself right after deploying.
async function claimLegacyData(env: Env, userId: string): Promise<void> {
    await env.DB.batch([
        env.DB.prepare('UPDATE alerts SET user_id = ? WHERE user_id IS NULL').bind(userId),
        env.DB.prepare('UPDATE devices SET user_id = ? WHERE user_id IS NULL').bind(userId),
    ]);
}

async function me(env: Env, userId: string): Promise<Response> {
    const usage = await env.DB.prepare('SELECT count FROM ai_usage WHERE user_id = ? AND day = ?')
        .bind(userId, new Date().toISOString().slice(0, 10))
        .first<{ count: number }>();
    return json({
        userId,
        aiRequestsToday: usage?.count ?? 0,
        aiDailyLimit: parseInt(env.AI_DAILY_LIMIT || '40', 10),
    });
}

/// App Store guideline 5.1.1(v): accounts created in-app must be deletable in-app.
async function deleteAccount(env: Env, userId: string): Promise<Response> {
    await env.DB.batch([
        env.DB.prepare('DELETE FROM alerts WHERE user_id = ?').bind(userId),
        env.DB.prepare('DELETE FROM devices WHERE user_id = ?').bind(userId),
        env.DB.prepare('DELETE FROM ai_usage WHERE user_id = ?').bind(userId),
        env.DB.prepare('DELETE FROM users WHERE id = ?').bind(userId),
    ]);
    return new Response(null, { status: 204 });
}

// MARK: - Alerts (all scoped to the signed-in user)

async function listAlerts(env: Env, userId: string): Promise<Response> {
    const { results } = await env.DB.prepare(
        `SELECT * FROM alerts WHERE user_id = ? AND type IN ('price', 'uoa', 'earnings')
         ORDER BY status DESC, created_at DESC`
    )
        .bind(userId)
        .all<Alert>();
    return json(results ?? []);
}

async function createAlert(request: Request, env: Env, userId: string): Promise<Response> {
    const body = await request.json<CreateAlertBody>();
    if (!body.type || !body.symbol) return error('type and symbol are required');
    if (!ALERT_TYPES.includes(body.type)) return error(`type must be one of ${ALERT_TYPES.join(', ')}`);

    const result = await env.DB.prepare(`
        INSERT INTO alerts (user_id, type, symbol, direction, threshold, days_before, status, created_at, note)
        VALUES (?, ?, ?, ?, ?, ?, 'active', ?, ?)
    `).bind(
        userId,
        body.type,
        body.symbol.toUpperCase(),
        body.direction ?? null,
        body.threshold ?? null,
        body.days_before ?? null,
        nowSeconds(),
        body.note ?? null
    ).run();
    const alert = await env.DB.prepare('SELECT * FROM alerts WHERE id = ? AND user_id = ?')
        .bind(result.meta.last_row_id, userId)
        .first<Alert>();
    return json(alert, 201);
}

async function updateAlert(id: number, request: Request, env: Env, userId: string): Promise<Response> {
    const body = await request.json<UpdateAlertBody>();
    const fields: string[] = [];
    const values: unknown[] = [];

    if (body.status !== undefined) { fields.push('status = ?'); values.push(body.status); }
    if (body.threshold !== undefined) { fields.push('threshold = ?'); values.push(body.threshold); }
    if (body.direction !== undefined) { fields.push('direction = ?'); values.push(body.direction); }
    if (body.days_before !== undefined) { fields.push('days_before = ?'); values.push(body.days_before); }
    if (body.note !== undefined) { fields.push('note = ?'); values.push(body.note); }

    // If reactivating, clear the triggered fields so cron can re-evaluate cleanly.
    if (body.status === 'active') {
        fields.push('triggered_at = NULL', 'triggered_value = NULL');
    }

    if (fields.length === 0) return error('no fields to update');

    values.push(id, userId);
    await env.DB.prepare(`UPDATE alerts SET ${fields.join(', ')} WHERE id = ? AND user_id = ?`)
        .bind(...values)
        .run();
    const alert = await env.DB.prepare('SELECT * FROM alerts WHERE id = ? AND user_id = ?')
        .bind(id, userId)
        .first<Alert>();
    if (!alert) return error('not found', 404);
    return json(alert);
}

async function deleteAlert(id: number, env: Env, userId: string): Promise<Response> {
    await env.DB.prepare('DELETE FROM alerts WHERE id = ? AND user_id = ?').bind(id, userId).run();
    return new Response(null, { status: 204 });
}

// MARK: - Devices

async function registerDevice(request: Request, env: Env, userId: string): Promise<Response> {
    const body = await request.json<DeviceRegisterBody>();
    if (!body.token) return error('token is required');
    const environment = body.environment === 'production' ? 'production' : 'sandbox';
    const now = nowSeconds();
    // A token moves to whoever is signed in on that phone now (account switch on one device).
    await env.DB.prepare(`
        INSERT INTO devices (token, user_id, environment, created_at, last_seen) VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(token) DO UPDATE SET
            user_id = excluded.user_id,
            environment = excluded.environment,
            last_seen = excluded.last_seen
    `).bind(body.token, userId, environment, now, now).run();
    return json({ ok: true });
}

async function unregisterDevice(request: Request, env: Env, userId: string): Promise<Response> {
    const body = await request.json<{ token?: string }>();
    if (!body.token) return error('token is required');
    await env.DB.prepare('DELETE FROM devices WHERE token = ? AND user_id = ?').bind(body.token, userId).run();
    return json({ ok: true });
}

// MARK: - Admin

async function testPush(request: Request, env: Env): Promise<Response> {
    const body = await request.json<{ userId?: string }>().catch(() => ({}) as { userId?: string });
    const stmt = body.userId
        ? env.DB.prepare('SELECT token, environment FROM devices WHERE user_id = ?').bind(body.userId)
        : env.DB.prepare('SELECT token, environment FROM devices');
    const devices = (await stmt.all<Device>()).results ?? [];
    if (devices.length === 0) return error('no devices registered', 404);
    let sent = 0;
    const failures: string[] = [];
    for (const device of devices) {
        try {
            await sendPush(env, device, 'Nexo Test', 'Push notifications sind eingerichtet.', {
                alertId: 0,
                symbol: 'TEST',
                type: 'price',
            });
            sent++;
        } catch (err) {
            if (err instanceof DeadDeviceTokenError) {
                await env.DB.prepare('DELETE FROM devices WHERE token = ?').bind(device.token).run();
            }
            failures.push((err as Error).message);
        }
    }
    return json({ sent, failures });
}

// MARK: - Worker entry

export default {
    async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
        const url = new URL(request.url);
        const path = url.pathname;
        const method = request.method.toUpperCase();

        try {
            // Public routes
            if (path === '/' && method === 'GET') {
                return json({ service: 'nexo-backend', status: 'ok' });
            }
            if (path === '/auth/apple' && method === 'POST') {
                return await signInWithApple(request, env);
            }

            // Admin routes (ADMIN_SECRET, never shipped in the app)
            if (path.startsWith('/admin/')) {
                if (!isAdmin(request, env)) return error('unauthorized', 401);
                if (path === '/admin/test-push' && method === 'POST') return await testPush(request, env);
                if (path === '/admin/run-eval' && method === 'POST') {
                    await runEvaluation(env);
                    return json({ ok: true });
                }
                return error('not found', 404);
            }

            // Everything else needs a signed-in user.
            const token = bearer(request);
            const userId = token ? await verifySessionToken(token, env) : null;
            if (!userId) return error('unauthorized', 401);

            if (path === '/me' && method === 'GET') return await me(env, userId);
            if (path === '/account' && method === 'DELETE') return await deleteAccount(env, userId);
            if (path === '/devices/register' && method === 'POST') return await registerDevice(request, env, userId);
            if (path === '/devices/unregister' && method === 'POST') return await unregisterDevice(request, env, userId);
            if (path === '/alerts' && method === 'GET') return await listAlerts(env, userId);
            if (path === '/alerts' && method === 'POST') return await createAlert(request, env, userId);
            const alertIdMatch = path.match(/^\/alerts\/(\d+)$/);
            if (alertIdMatch) {
                const id = parseInt(alertIdMatch[1], 10);
                if (method === 'PATCH') return await updateAlert(id, request, env, userId);
                if (method === 'DELETE') return await deleteAlert(id, env, userId);
            }
            if (path === '/ai/messages' && method === 'POST') {
                try {
                    return json(await proxyMessages(request, env, userId));
                } catch (err) {
                    if (err instanceof AiLimitError) return error(err.message, 429);
                    if (err instanceof AiInputError) return error(err.message, 400);
                    throw err;
                }
            }
            if (path.startsWith('/finnhub/') && method === 'GET') return await proxyFinnhub(url, env, ctx);

            return error('not found', 404);
        } catch (err) {
            console.error('handler error', err);
            return error('internal error', 500);
        }
    },

    async scheduled(_controller: ScheduledController, env: Env, ctx: ExecutionContext): Promise<void> {
        ctx.waitUntil(runEvaluation(env));
    },
};
