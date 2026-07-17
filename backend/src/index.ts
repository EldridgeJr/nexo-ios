import { Env, CreateAlertBody, UpdateAlertBody, DeviceRegisterBody, Alert } from './types';
import { runEvaluation } from './eval';
import { sendPush } from './apns';

const json = (data: unknown, status = 200): Response =>
    new Response(JSON.stringify(data), {
        status,
        headers: { 'content-type': 'application/json' },
    });

const error = (message: string, status = 400): Response =>
    json({ error: message }, status);

function authorized(request: Request, env: Env): boolean {
    const header = request.headers.get('authorization') ?? '';
    const match = header.match(/^Bearer\s+(.+)$/i);
    return match?.[1] === env.SHARED_SECRET;
}

// MARK: - Routes

async function listAlerts(env: Env): Promise<Response> {
    const { results } = await env.DB.prepare(
        'SELECT * FROM alerts ORDER BY status DESC, created_at DESC'
    ).all<Alert>();
    return json(results ?? []);
}

async function createAlert(request: Request, env: Env): Promise<Response> {
    const body = await request.json<CreateAlertBody>();
    if (!body.type || !body.symbol) return error('type and symbol are required');

    const now = Math.floor(Date.now() / 1000);
    const stmt = env.DB.prepare(`
        INSERT INTO alerts (type, symbol, direction, threshold, days_before, status, created_at, note)
        VALUES (?, ?, ?, ?, ?, 'active', ?, ?)
    `).bind(
        body.type,
        body.symbol.toUpperCase(),
        body.direction ?? null,
        body.threshold ?? null,
        body.days_before ?? null,
        now,
        body.note ?? null
    );
    const result = await stmt.run();
    const id = result.meta.last_row_id;
    const alert = await env.DB.prepare('SELECT * FROM alerts WHERE id = ?')
        .bind(id)
        .first<Alert>();
    return json(alert, 201);
}

async function updateAlert(id: number, request: Request, env: Env): Promise<Response> {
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

    values.push(id);
    await env.DB.prepare(`UPDATE alerts SET ${fields.join(', ')} WHERE id = ?`)
        .bind(...values)
        .run();
    const alert = await env.DB.prepare('SELECT * FROM alerts WHERE id = ?')
        .bind(id)
        .first<Alert>();
    if (!alert) return error('not found', 404);
    return json(alert);
}

async function deleteAlert(id: number, env: Env): Promise<Response> {
    await env.DB.prepare('DELETE FROM alerts WHERE id = ?').bind(id).run();
    return new Response(null, { status: 204 });
}

async function testPush(env: Env): Promise<Response> {
    const { results } = await env.DB.prepare('SELECT token FROM devices').all<{ token: string }>();
    const tokens = (results ?? []).map((d) => d.token);
    if (tokens.length === 0) return error('no devices registered', 404);
    let sent = 0;
    let failures: string[] = [];
    for (const token of tokens) {
        try {
            await sendPush(
                env,
                token,
                'Nexo Test',
                'Push notifications sind eingerichtet.',
                { alertId: 0, symbol: 'TEST', type: 'price' }
            );
            sent++;
        } catch (err) {
            failures.push((err as Error).message);
        }
    }
    return json({ sent, failures });
}

async function registerDevice(request: Request, env: Env): Promise<Response> {
    const body = await request.json<DeviceRegisterBody>();
    if (!body.token) return error('token is required');
    const now = Math.floor(Date.now() / 1000);
    await env.DB.prepare(`
        INSERT INTO devices (token, created_at, last_seen) VALUES (?, ?, ?)
        ON CONFLICT(token) DO UPDATE SET last_seen = excluded.last_seen
    `).bind(body.token, now, now).run();
    return json({ ok: true });
}

// MARK: - Worker entry

export default {
    async fetch(request: Request, env: Env): Promise<Response> {
        if (!authorized(request, env)) {
            return error('unauthorized', 401);
        }

        const url = new URL(request.url);
        const path = url.pathname;
        const method = request.method.toUpperCase();

        try {
            if (path === '/' && method === 'GET') {
                return json({ service: 'nexo-backend', status: 'ok' });
            }
            if (path === '/devices/register' && method === 'POST') {
                return await registerDevice(request, env);
            }
            if (path === '/alerts' && method === 'GET') {
                return await listAlerts(env);
            }
            if (path === '/alerts' && method === 'POST') {
                return await createAlert(request, env);
            }
            const alertIdMatch = path.match(/^\/alerts\/(\d+)$/);
            if (alertIdMatch) {
                const id = parseInt(alertIdMatch[1], 10);
                if (method === 'PATCH') return await updateAlert(id, request, env);
                if (method === 'DELETE') return await deleteAlert(id, env);
            }
            // Manual triggers — used for testing outside cron windows.
            if (path === '/admin/test-push' && method === 'POST') {
                return await testPush(env);
            }
            if (path === '/admin/run-eval' && method === 'POST') {
                await runEvaluation(env);
                return json({ ok: true });
            }
            return error('not found', 404);
        } catch (err) {
            console.error('handler error', err);
            return error((err as Error).message ?? 'internal error', 500);
        }
    },

    async scheduled(_controller: ScheduledController, env: Env, ctx: ExecutionContext): Promise<void> {
        ctx.waitUntil(runEvaluation(env));
    },
};
