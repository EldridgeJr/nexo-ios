/// APNs HTTP/2 push sender. Uses token-based auth (.p8 key + JWT).
/// All four APNS_* secrets must be set; until they are, sendPush logs and returns.

import { Env, Device } from './types';

const APNS_PATH = (token: string) => `/3/device/${token}`;
const APNS_HOSTS = {
    sandbox: 'api.sandbox.push.apple.com',
    production: 'api.push.apple.com',
} as const;

/// Thrown when APNs says the token is permanently invalid; callers should delete the device.
export class DeadDeviceTokenError extends Error {}

interface JwtCache { token: string; createdAt: number }
let jwtCache: JwtCache | null = null;

function base64url(input: ArrayBuffer | string): string {
    const bytes = typeof input === 'string' ? new TextEncoder().encode(input) : new Uint8Array(input);
    let str = '';
    for (let i = 0; i < bytes.length; i++) str += String.fromCharCode(bytes[i]);
    return btoa(str).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function pemToArrayBuffer(pem: string): ArrayBuffer {
    const cleaned = pem
        .replace(/-----BEGIN PRIVATE KEY-----/g, '')
        .replace(/-----END PRIVATE KEY-----/g, '')
        .replace(/\s+/g, '');
    const binary = atob(cleaned);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    return bytes.buffer;
}

async function jwt(env: Env): Promise<string> {
    if (jwtCache && Date.now() - jwtCache.createdAt < 50 * 60 * 1000) {
        return jwtCache.token;
    }
    const keyId = env.APNS_KEY_ID;
    const teamId = env.APNS_TEAM_ID;
    const pem = env.APNS_PRIVATE_KEY;
    if (!keyId || !teamId || !pem) throw new Error('APNS secrets not configured');

    const header = { alg: 'ES256', kid: keyId };
    const claims = { iss: teamId, iat: Math.floor(Date.now() / 1000) };
    const headerB64 = base64url(JSON.stringify(header));
    const claimsB64 = base64url(JSON.stringify(claims));
    const signingInput = `${headerB64}.${claimsB64}`;

    const key = await crypto.subtle.importKey(
        'pkcs8',
        pemToArrayBuffer(pem),
        { name: 'ECDSA', namedCurve: 'P-256' },
        false,
        ['sign']
    );
    const sig = await crypto.subtle.sign(
        { name: 'ECDSA', hash: { name: 'SHA-256' } },
        key,
        new TextEncoder().encode(signingInput)
    );
    const token = `${signingInput}.${base64url(sig)}`;
    jwtCache = { token, createdAt: Date.now() };
    return token;
}

interface PushMeta { alertId: number; symbol: string; type: string }

export async function sendPush(
    env: Env,
    device: Device,
    title: string,
    body: string,
    meta: PushMeta
): Promise<void> {
    if (!env.APNS_KEY_ID || !env.APNS_TEAM_ID || !env.APNS_PRIVATE_KEY || !env.APNS_BUNDLE_ID) {
        console.log('APNS not configured — skipping push', { title, body, meta });
        return;
    }
    const token = await jwt(env);
    const payload = {
        aps: {
            alert: { title, body },
            sound: 'default',
            'mutable-content': 1,
        },
        nexo: meta,
    };
    const host = APNS_HOSTS[device.environment] ?? APNS_HOSTS.sandbox;
    const resp = await fetch(`https://${host}${APNS_PATH(device.token)}`, {
        method: 'POST',
        headers: {
            authorization: `bearer ${token}`,
            'apns-topic': env.APNS_BUNDLE_ID,
            'apns-push-type': 'alert',
            'apns-priority': '10',
            'content-type': 'application/json',
        },
        body: JSON.stringify(payload),
    });
    if (!resp.ok) {
        const text = await resp.text();
        // 410 = app uninstalled / token retired; BadDeviceToken = wrong environment or garbage.
        if (resp.status === 410 || text.includes('BadDeviceToken') || text.includes('Unregistered')) {
            throw new DeadDeviceTokenError(`apns ${resp.status}: ${text}`);
        }
        throw new Error(`apns ${resp.status}: ${text}`);
    }
}
