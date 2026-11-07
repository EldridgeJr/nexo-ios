/// Authentication: verifies Sign in with Apple identity tokens and issues/validates
/// Nexo's own session tokens (HS256 JWTs signed with SESSION_SECRET).
/// Uses WebCrypto only, no third-party JWT library.

import { Env } from './types';

const APPLE_ISSUER = 'https://appleid.apple.com';
const APPLE_KEYS_URL = 'https://appleid.apple.com/auth/keys';
const SESSION_TTL_SECONDS = 90 * 24 * 60 * 60; // 90 days; the app silently re-auths after that.

// MARK: - base64url helpers

function base64urlEncode(input: ArrayBuffer | Uint8Array | string): string {
    const bytes =
        typeof input === 'string'
            ? new TextEncoder().encode(input)
            : input instanceof Uint8Array
              ? input
              : new Uint8Array(input);
    let str = '';
    for (let i = 0; i < bytes.length; i++) str += String.fromCharCode(bytes[i]);
    return btoa(str).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function base64urlDecode(input: string): Uint8Array {
    const padded = input.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((input.length + 3) % 4);
    const binary = atob(padded);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    return bytes;
}

function decodeJson<T>(segment: string): T {
    return JSON.parse(new TextDecoder().decode(base64urlDecode(segment))) as T;
}

// MARK: - Apple identity token

interface AppleJwk {
    kty: string;
    kid: string;
    use: string;
    alg: string;
    n: string;
    e: string;
}

export interface AppleIdentity {
    sub: string;
    email?: string;
}

let appleKeysCache: { keys: AppleJwk[]; fetchedAt: number } | null = null;

async function appleKeys(forceRefresh = false): Promise<AppleJwk[]> {
    if (!forceRefresh && appleKeysCache && Date.now() - appleKeysCache.fetchedAt < 60 * 60 * 1000) {
        return appleKeysCache.keys;
    }
    const resp = await fetch(APPLE_KEYS_URL);
    if (!resp.ok) throw new Error(`apple keys fetch failed: ${resp.status}`);
    const body = (await resp.json()) as { keys: AppleJwk[] };
    appleKeysCache = { keys: body.keys, fetchedAt: Date.now() };
    return body.keys;
}

/// Verifies an identity token from ASAuthorizationAppleIDCredential.identityToken.
/// Checks signature (RS256 against Apple's JWKS), issuer, audience (bundle ID) and expiry.
export async function verifyAppleIdentityToken(token: string, env: Env): Promise<AppleIdentity> {
    const parts = token.split('.');
    if (parts.length !== 3) throw new Error('malformed identity token');
    const [headerB64, payloadB64, sigB64] = parts;

    const header = decodeJson<{ kid?: string; alg?: string }>(headerB64);
    if (header.alg !== 'RS256' || !header.kid) throw new Error('unexpected token algorithm');

    let jwk = (await appleKeys()).find((k) => k.kid === header.kid);
    if (!jwk) jwk = (await appleKeys(true)).find((k) => k.kid === header.kid); // key rotation
    if (!jwk) throw new Error('unknown signing key');

    const key = await crypto.subtle.importKey(
        'jwk',
        { kty: jwk.kty, n: jwk.n, e: jwk.e, alg: 'RS256', ext: true },
        { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
        false,
        ['verify']
    );
    const valid = await crypto.subtle.verify(
        'RSASSA-PKCS1-v1_5',
        key,
        base64urlDecode(sigB64),
        new TextEncoder().encode(`${headerB64}.${payloadB64}`)
    );
    if (!valid) throw new Error('invalid token signature');

    const claims = decodeJson<{ iss?: string; aud?: string; exp?: number; sub?: string; email?: string }>(
        payloadB64
    );
    if (claims.iss !== APPLE_ISSUER) throw new Error('invalid issuer');
    if (claims.aud !== env.APPLE_BUNDLE_ID) throw new Error('invalid audience');
    if (!claims.exp || claims.exp < Math.floor(Date.now() / 1000)) throw new Error('token expired');
    if (!claims.sub) throw new Error('missing subject');

    return { sub: claims.sub, email: claims.email };
}

// MARK: - Nexo session tokens

async function hmacKey(secret: string): Promise<CryptoKey> {
    return crypto.subtle.importKey(
        'raw',
        new TextEncoder().encode(secret),
        { name: 'HMAC', hash: 'SHA-256' },
        false,
        ['sign', 'verify']
    );
}

export async function issueSessionToken(userId: string, env: Env): Promise<string> {
    const now = Math.floor(Date.now() / 1000);
    const headerB64 = base64urlEncode(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
    const payloadB64 = base64urlEncode(JSON.stringify({ sub: userId, iat: now, exp: now + SESSION_TTL_SECONDS }));
    const signingInput = `${headerB64}.${payloadB64}`;
    const sig = await crypto.subtle.sign('HMAC', await hmacKey(env.SESSION_SECRET), new TextEncoder().encode(signingInput));
    return `${signingInput}.${base64urlEncode(sig)}`;
}

/// Returns the user ID for a valid, unexpired session token, or null.
export async function verifySessionToken(token: string, env: Env): Promise<string | null> {
    const parts = token.split('.');
    if (parts.length !== 3) return null;
    const [headerB64, payloadB64, sigB64] = parts;
    let valid = false;
    try {
        valid = await crypto.subtle.verify(
            'HMAC',
            await hmacKey(env.SESSION_SECRET),
            base64urlDecode(sigB64),
            new TextEncoder().encode(`${headerB64}.${payloadB64}`)
        );
    } catch {
        return null;
    }
    if (!valid) return null;
    try {
        const claims = decodeJson<{ sub?: string; exp?: number }>(payloadB64);
        if (!claims.sub || !claims.exp || claims.exp < Math.floor(Date.now() / 1000)) return null;
        return claims.sub;
    } catch {
        return null;
    }
}

/// Constant-time-ish string compare for the admin secret.
export function safeEqual(a: string, b: string): boolean {
    if (a.length !== b.length) return false;
    let diff = 0;
    for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
    return diff === 0;
}
