/// Finnhub proxy. The app calls /finnhub/<path>?<query>; the Worker adds the API key.
/// Only the endpoints the app uses are allowed, and responses are cached at the edge so
/// many users looking at the same ticker share one upstream call (Finnhub rate limits
/// are per API key, not per user).

import { Env } from './types';

const BASE = 'https://finnhub.io/api/v1';

/// Allowed path -> edge cache TTL in seconds.
const ALLOWED: Record<string, number> = {
    '/quote': 15,
    '/stock/profile2': 24 * 3600,
    '/search': 3600,
    '/company-news': 600,
    '/stock/recommendation': 6 * 3600,
    '/stock/metric': 6 * 3600,
    '/news': 300,
    '/calendar/earnings': 3600,
};

export async function proxyFinnhub(url: URL, env: Env, ctx: ExecutionContext): Promise<Response> {
    const path = url.pathname.replace(/^\/finnhub/, '');
    const ttl = ALLOWED[path];
    if (ttl === undefined) {
        return new Response(JSON.stringify({ error: 'endpoint not allowed' }), {
            status: 404,
            headers: { 'content-type': 'application/json' },
        });
    }

    // Cache key: path + sorted query, without any user-supplied token.
    const params = new URLSearchParams(url.search);
    params.delete('token');
    params.sort();
    const cacheKey = new Request(`https://finnhub-cache.nexo${path}?${params.toString()}`);
    const cache = caches.default;
    const cached = await cache.match(cacheKey);
    if (cached) return cached;

    params.set('token', env.FINNHUB_API_KEY);
    const upstream = await fetch(`${BASE}${path}?${params.toString()}`);
    const body = await upstream.text();
    const response = new Response(body, {
        status: upstream.status,
        headers: {
            'content-type': upstream.headers.get('content-type') ?? 'application/json',
            'cache-control': `public, max-age=${ttl}`,
        },
    });
    if (upstream.ok) ctx.waitUntil(cache.put(cacheKey, response.clone()));
    return response;
}
