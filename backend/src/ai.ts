/// Claude proxy. The app sends {system, messages, max_tokens}; the Worker holds the API key,
/// pins the model, caps max_tokens and enforces a per-user daily request limit.

import Anthropic from '@anthropic-ai/sdk';
import { Env } from './types';

const MAX_TOKENS_CAP = 3000;
const MAX_INPUT_CHARS = 60_000; // rough guard against someone pasting a novel through the proxy

interface AiRequestBody {
    system?: string;
    messages?: { role: string; content: string }[];
    max_tokens?: number;
}

export class AiLimitError extends Error {}
export class AiInputError extends Error {}

function utcDay(): string {
    return new Date().toISOString().slice(0, 10);
}

/// Increments today's counter and throws AiLimitError once the limit is exceeded.
async function consumeQuota(env: Env, userId: string): Promise<void> {
    const limit = parseInt(env.AI_DAILY_LIMIT || '40', 10);
    const row = await env.DB.prepare(`
        INSERT INTO ai_usage (user_id, day, count) VALUES (?, ?, 1)
        ON CONFLICT(user_id, day) DO UPDATE SET count = count + 1
        RETURNING count
    `).bind(userId, utcDay()).first<{ count: number }>();
    if ((row?.count ?? 0) > limit) {
        throw new AiLimitError(`daily AI limit of ${limit} requests reached`);
    }
}

function validate(body: AiRequestBody): { system: string; messages: Anthropic.MessageParam[]; maxTokens: number } {
    if (!Array.isArray(body.messages) || body.messages.length === 0 || body.messages.length > 10) {
        throw new AiInputError('messages must be a non-empty array (max 10)');
    }
    let chars = (body.system ?? '').length;
    const messages: Anthropic.MessageParam[] = body.messages.map((m) => {
        if ((m.role !== 'user' && m.role !== 'assistant') || typeof m.content !== 'string') {
            throw new AiInputError('each message needs role user|assistant and string content');
        }
        chars += m.content.length;
        return { role: m.role, content: m.content };
    });
    if (chars > MAX_INPUT_CHARS) throw new AiInputError('input too long');
    const maxTokens = Math.min(Math.max(body.max_tokens ?? 1000, 1), MAX_TOKENS_CAP);
    return { system: body.system ?? '', messages, maxTokens };
}

/// Returns `{ content: [{type: "text", text}] }`, the subset of the Messages API response the app reads.
export async function proxyMessages(request: Request, env: Env, userId: string): Promise<unknown> {
    const { system, messages, maxTokens } = validate(await request.json<AiRequestBody>());
    await consumeQuota(env, userId);

    const client = new Anthropic({ apiKey: env.ANTHROPIC_API_KEY });
    const response = await client.messages.create({
        model: env.ANTHROPIC_MODEL,
        max_tokens: maxTokens,
        ...(system ? { system } : {}),
        messages,
    });

    const content: { type: 'text'; text: string }[] = [];
    for (const block of response.content) {
        if (block.type === 'text') content.push({ type: 'text', text: block.text });
    }
    return { content, stop_reason: response.stop_reason };
}
