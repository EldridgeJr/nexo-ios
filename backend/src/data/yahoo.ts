/// Yahoo Finance helpers — quotes (with pre/post market) + options chain.
/// Same crumb/cookie handshake the iOS app uses.

const UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)';

interface CrumbState {
    crumb: string;
    cookies: string;
    fetchedAt: number;
}

let crumbCache: CrumbState | null = null;

async function ensureCrumb(): Promise<CrumbState> {
    if (crumbCache && Date.now() - crumbCache.fetchedAt < 30 * 60 * 1000) {
        return crumbCache;
    }
    // Step 1: hit fc.yahoo.com to get cookies
    const cookieResp = await fetch('https://fc.yahoo.com/', {
        headers: { 'user-agent': UA },
    });
    const cookies = cookieResp.headers.get('set-cookie') ?? '';

    // Step 2: get crumb
    const crumbResp = await fetch('https://query1.finance.yahoo.com/v1/test/getcrumb', {
        headers: { 'user-agent': UA, cookie: cookies },
    });
    const crumb = (await crumbResp.text()).trim();
    if (!crumb) throw new Error('failed to fetch yahoo crumb');

    crumbCache = { crumb, cookies, fetchedAt: Date.now() };
    return crumbCache;
}

export interface YahooQuote {
    symbol: string;
    regularMarketPrice?: number;
    regularMarketChangePercent?: number;
    marketState?: string;
    preMarketPrice?: number;
    postMarketPrice?: number;
}

export async function quotes(symbols: string[]): Promise<YahooQuote[]> {
    if (symbols.length === 0) return [];
    const { crumb, cookies } = await ensureCrumb();
    const url = `https://query1.finance.yahoo.com/v7/finance/quote?symbols=${encodeURIComponent(
        symbols.join(',')
    )}&crumb=${encodeURIComponent(crumb)}`;
    const resp = await fetch(url, { headers: { 'user-agent': UA, cookie: cookies } });
    if (resp.status === 401) {
        crumbCache = null;
        return quotes(symbols);
    }
    if (!resp.ok) throw new Error(`yahoo quotes ${resp.status}`);
    const data = await resp.json<{ quoteResponse: { result?: YahooQuote[] } }>();
    return data.quoteResponse.result ?? [];
}

export interface YahooContract {
    strike: number;
    expiration: number;
    volume?: number;
    openInterest?: number;
    impliedVolatility?: number;
}

export interface YahooOptionsChain {
    symbol: string;
    spot: number | null;
    calls: YahooContract[];
    puts: YahooContract[];
}

export async function optionsChain(symbol: string): Promise<YahooOptionsChain | null> {
    const { crumb, cookies } = await ensureCrumb();
    const url = `https://query1.finance.yahoo.com/v7/finance/options/${encodeURIComponent(
        symbol
    )}?crumb=${encodeURIComponent(crumb)}`;
    const resp = await fetch(url, { headers: { 'user-agent': UA, cookie: cookies } });
    if (resp.status === 401) {
        crumbCache = null;
        return optionsChain(symbol);
    }
    if (!resp.ok) return null;
    const data = await resp.json<any>();
    const result = data?.optionChain?.result?.[0];
    const block = result?.options?.[0];
    if (!block) return null;
    return {
        symbol,
        spot: result?.quote?.regularMarketPrice ?? null,
        calls: block.calls ?? [],
        puts: block.puts ?? [],
    };
}
