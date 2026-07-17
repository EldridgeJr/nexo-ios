/* global React */
// =======================================================================
// Nexo — PnL Share Card  (reusable, value-swappable)
// One <PnLCard> renders any variant / format / state from a `data` object.
// Sentiment (gain vs loss) is derived from the numbers, not passed in.
// =======================================================================

const ACCENT = {
  pos:  "#e3f70c",            // chartreuse "Ignition"
  posDim: "#d5e800",
  posSoft: "rgba(227,247,12,",
  neg:  "#ff7351",            // coral
  negDim: "#ff5a33",
  negSoft: "rgba(255,115,81,",
};
const BRAND = "#e3f70c";      // logo N is ALWAYS chartreuse — the constant signature
const FD = "'Space Grotesk', system-ui, sans-serif";
const FB = "'Manrope', system-ui, sans-serif";

// ---- formatting -------------------------------------------------------
function fmtUSD(n) {
  const neg = n < 0;
  const abs = Math.abs(n);
  let body;
  if (abs >= 1000) {
    const k = abs / 1000;
    const r = Math.round(k * 10) / 10;
    body = "$" + r.toLocaleString("en-US", { maximumFractionDigits: 1 }) + "K";
  } else {
    body = "$" + Math.round(abs).toLocaleString("en-US");
  }
  return (neg ? "\u2212" : "") + body;
}
function fmtSignedUSD(n) {
  const s = fmtUSD(Math.abs(n));
  return (n >= 0 ? "+" : "\u2212") + s;
}
function fmtPct(p) {
  const s = Math.abs(p).toFixed(2);
  return (p >= 0 ? "+" : "\u2212") + s + "%";
}
// auto-fit hero font so the % string never overruns its column
function heroFont(str, maxW, base) {
  const fit = maxW / (str.length * 0.60);
  return Math.min(base, fit);
}

// ---- brand logo glyph (mask = recolorable) ----------------------------
function LogoGlyph({ size, color, opacity = 1, style = {} }) {
  return (
    <div style={{
      width: size, height: size, background: color, opacity,
      WebkitMaskImage: "url(assets/nexo-logo.png)", maskImage: "url(assets/nexo-logo.png)",
      WebkitMaskSize: "contain", maskSize: "contain",
      WebkitMaskRepeat: "no-repeat", maskRepeat: "no-repeat",
      WebkitMaskPosition: "center", maskPosition: "center",
      flexShrink: 0, ...style,
    }} />
  );
}

// uppercase microtype label
function Micro({ children, color = "#adabaa", size = 22, tracking = "0.2em", weight = 700, style = {} }) {
  return (
    <span style={{
      fontFamily: FD, fontWeight: weight, fontSize: size, letterSpacing: tracking,
      textTransform: "uppercase", color, lineHeight: 1, ...style,
    }}>{children}</span>
  );
}

// =======================================================================
// Abstract brand elements (the "dezentes 3D/Grafik-Element")
// =======================================================================

// A — quiet: large monochrome N watermark, barely there
function WatermarkN({ accent }) {
  return null;
}

// B — kinetic sparkline that crosses the whole card
function Sparkline({ accent, positive, w, h }) {
  // build a believable jagged path trending up (or down)
  const pts = positive
    ? [0.06, 0.10, 0.04, 0.16, 0.12, 0.28, 0.24, 0.42, 0.38, 0.58, 0.52, 0.74, 0.70, 0.88, 0.82, 1.0]
    : [0.94, 0.90, 0.96, 0.82, 0.86, 0.70, 0.74, 0.56, 0.60, 0.40, 0.46, 0.26, 0.30, 0.14, 0.18, 0.02];
  const n = pts.length;
  const x = (i) => (i / (n - 1)) * w;
  const y = (v) => h - v * h;
  let d = `M ${x(0)} ${y(pts[0])}`;
  for (let i = 1; i < n; i++) {
    const cx = (x(i - 1) + x(i)) / 2;
    d += ` C ${cx} ${y(pts[i - 1])}, ${cx} ${y(pts[i])}, ${x(i)} ${y(pts[i])}`;
  }
  const area = d + ` L ${w} ${h} L 0 ${h} Z`;
  const gid = "spk" + (positive ? "p" : "n");
  return (
    <svg width={w} height={h} viewBox={`0 0 ${w} ${h}`} style={{ position: "absolute", inset: 0, width: "100%", height: "100%" }} preserveAspectRatio="none">
      <defs>
        <linearGradient id={gid} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor={accent} stopOpacity="0.20" />
          <stop offset="1" stopColor={accent} stopOpacity="0" />
        </linearGradient>
        <filter id={gid + "g"} x="-20%" y="-20%" width="140%" height="140%">
          <feGaussianBlur stdDeviation="7" result="b" />
          <feMerge><feMergeNode in="b" /><feMergeNode in="SourceGraphic" /></feMerge>
        </filter>
      </defs>
      <path d={area} fill={`url(#${gid})`} />
      <path d={d} fill="none" stroke={accent} strokeWidth="6" strokeLinecap="round"
        strokeLinejoin="round" opacity="0.85" filter={`url(#${gid}g)`} />
      <circle cx={x(n - 1)} cy={y(pts[n - 1])} r="11" fill={accent} filter={`url(#${gid}g)`} />
    </svg>
  );
}

// C — expressive: layered hexagon mesh + diagonal kinetic strokes + ghost N
function HexMesh({ accent, positive }) {
  const hex = (cx, cy, r, op, sw) => {
    const pts = [];
    for (let i = 0; i < 6; i++) {
      const a = (Math.PI / 180) * (60 * i - 90);
      pts.push(`${(cx + r * Math.cos(a)).toFixed(1)},${(cy + r * Math.sin(a)).toFixed(1)}`);
    }
    return <polygon key={`${cx}-${r}`} points={pts.join(" ")} fill="none" stroke={accent} strokeOpacity={op} strokeWidth={sw} />;
  };
  return (
    <div style={{ position: "absolute", inset: 0, overflow: "hidden" }}>
      {/* diagonal kinetic strokes echoing the logo's parallel bars */}
      <svg viewBox="0 0 1080 1920" style={{ position: "absolute", inset: 0, width: "100%", height: "100%" }} preserveAspectRatio="none">
        <g opacity="0.5">
          <line x1="-100" y1="1500" x2="700" y2="-100" stroke={accent} strokeOpacity="0.10" strokeWidth="120" />
          <line x1="120" y1="1700" x2="920" y2="100" stroke={accent} strokeOpacity="0.06" strokeWidth="120" />
        </g>
        <g transform="translate(820,1480)">
          {hex(0, 0, 360, 0.16, 2)}
          {hex(0, 0, 250, 0.12, 2)}
          {hex(0, 0, 150, 0.10, 2)}
        </g>
      </svg>
    </div>
  );
}

// =======================================================================
// Background — brand glow OR custom image with readability overlay
// =======================================================================
function CardBackground({ accent, positive, useImage, glow }) {
  const soft = positive ? ACCENT.posSoft : ACCENT.negSoft;
  const glowTop = `${soft}${(0.16 * glow).toFixed(3)})`;
  const glowMid = `${soft}${(0.05 * glow).toFixed(3)})`;
  return (
    <>
      {/* base tonal gradient */}
      <div style={{ position: "absolute", inset: 0, background: "linear-gradient(180deg,#121210 0%,#0e0e0e 48%,#000000 100%)" }} />
      {useImage && (
        <>
          <img src="assets/custom-bg.jpg" alt="" style={{
            position: "absolute", inset: 0, width: "100%", height: "100%", objectFit: "cover",
            filter: "grayscale(1) contrast(1.05) brightness(0.42)",
          }} />
          {/* darkening scrims for legibility */}
          <div style={{ position: "absolute", inset: 0, background: "linear-gradient(180deg,rgba(8,8,8,0.55) 0%,rgba(8,8,8,0.30) 30%,rgba(8,8,8,0.78) 78%,rgba(0,0,0,0.94) 100%)" }} />
          <div style={{ position: "absolute", inset: 0, background: "radial-gradient(120% 70% at 50% 40%,transparent 30%,rgba(0,0,0,0.65) 100%)" }} />
        </>
      )}
      {/* signature accent glow */}
      <div style={{
        position: "absolute", inset: 0,
        background: `radial-gradient(90% 55% at 50% 32%, ${glowTop} 0%, ${glowMid} 35%, transparent 68%)`,
      }} />
    </>
  );
}

// =======================================================================
// Shared content pieces
// =======================================================================
function Brand({ logoSize, wordSize, gap = 18 }) {
  return (
    <div style={{ display: "flex", alignItems: "center", gap }}>
      <span style={{ fontFamily: FD, fontWeight: 900, fontSize: wordSize, letterSpacing: "-0.04em", color: BRAND, textTransform: "uppercase", lineHeight: 1 }}>NEXO</span>
    </div>
  );
}

function TickerBadge({ ticker, accent, fs = 24, py = 10, px = 18 }) {
  return (
    <span style={{
      display: "inline-flex", alignItems: "center", gap: 10,
      background: "rgba(38,38,38,0.6)", color: "#fff",
      fontFamily: FD, fontWeight: 700, fontSize: fs, letterSpacing: "0.12em",
      textTransform: "uppercase", padding: `${py}px ${px}px`, borderRadius: 4,
      boxShadow: "inset 0 0 0 1px rgba(255,255,255,0.08)",
    }}>
      <span style={{ width: fs * 0.4, height: fs * 0.4, borderRadius: "50%", background: accent, boxShadow: `0 0 10px ${accent}` }} />
      {ticker}
    </span>
  );
}

// options contract descriptor — Call/Put first, then ticker + details as plain text
function ContractChip({ data, accent, fs = 22, gap = 14 }) {
  const isCall = data.optionType === "CALL";
  const dot = <span style={{ width: 5, height: 5, borderRadius: "50%", background: "rgba(227,247,12,0.55)", flexShrink: 0 }} />;
  return (
    <div style={{ display: "flex", alignItems: "center", justifyContent: "center", gap, flexWrap: "wrap" }}>
      <span style={{
        display: "inline-flex", alignItems: "center", gap: 8,
        background: "var(--nexo-surface-container-highest)", color: "#fff",
        fontFamily: FD, fontWeight: 700, fontSize: fs, letterSpacing: "0.16em",
        textTransform: "uppercase", padding: `${fs * 0.34}px ${fs * 0.62}px`, borderRadius: 4, whiteSpace: "nowrap",
      }}>
        <svg width={fs * 0.82} height={fs * 0.82} viewBox="0 0 24 24" fill={isCall ? "#e3f70c" : "#ff7351"} style={{ flexShrink: 0, transform: isCall ? "scaleY(-1)" : "none" }}>
          <path d="M16 18l2.29-2.29-4.88-4.88-4 4L2 7.41 3.41 6l6 6 4-4 6.3 6.29L22 12v6z" />
        </svg>
        {data.optionType}
      </span>
      <Micro size={fs} color="#c9c8c6" tracking="0.14em" style={{ whiteSpace: "nowrap" }}>{data.ticker}</Micro>
      {dot}
      <Micro size={fs} color="#c9c8c6" tracking="0.14em" style={{ whiteSpace: "nowrap" }}>{"$" + data.strike} STRIKE</Micro>
      {dot}
      <Micro size={fs} color="#9a9a98" tracking="0.14em" style={{ whiteSpace: "nowrap" }}>EXP. {data.expiry}</Micro>
      {dot}
      <Micro size={fs} color="#9a9a98" tracking="0.14em" style={{ whiteSpace: "nowrap" }}>{data.contracts}&times; CONTRACTS</Micro>
    </div>
  );
}

function StatPanel({ rows, accent, fsLabel = 22, fsVal = 40, pad = 30 }) {
  return (
    <div style={{ background: "rgba(19,19,19,0.55)", backdropFilter: "blur(8px)", WebkitBackdropFilter: "blur(8px)", borderRadius: 10, boxShadow: "inset 0 0 0 1px rgba(255,255,255,0.05)", overflow: "hidden" }}>
      {rows.map((r, i) => (
        <div key={r.label} style={{
          display: "flex", alignItems: "center", justifyContent: "space-between",
          padding: `${pad}px ${pad + 4}px`,
          boxShadow: i > 0 ? "inset 0 1px 0 rgba(255,255,255,0.05)" : "none",
        }}>
          <Micro size={fsLabel} color="#9a9a98" style={{ whiteSpace: "nowrap" }}>{r.label}</Micro>
          <span style={{ fontFamily: FD, fontWeight: 700, fontSize: fsVal, letterSpacing: "-0.02em", color: r.accent ? accent : "#fff", fontVariantNumeric: "tabular-nums", whiteSpace: "nowrap" }}>{r.value}</span>
        </div>
      ))}
    </div>
  );
}

function TrendArrow({ positive, accent, size }) {
  // single icon, mirrored vertically for the up state — so profit & loss are identical shapes
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill={accent} style={{ flexShrink: 0, transform: positive ? "scaleY(-1)" : "none" }}>
      <path d="M16 18l2.29-2.29-4.88-4.88-4 4L2 7.41 3.41 6l6 6 4-4 6.3 6.29L22 12v6z" />
    </svg>
  );
}

// =======================================================================
// 9:16 layout (1080 × 1920)
// =======================================================================
function Card916({ variant, accent, positive, pct, pnl, data, useImage, glow }) {
  const heroShadow = `0 0 ${(80 * glow).toFixed(0)}px ${positive ? ACCENT.posSoft : ACCENT.negSoft}${(0.45 * glow).toFixed(3)})`;
  return (
    <div style={{ position: "absolute", inset: 0, display: "flex", flexDirection: "column", padding: 80, boxSizing: "border-box" }}>
      {/* options contract descriptor (ticker lives here) */}
      <div>
        <ContractChip data={data} accent={accent} fs={18} gap={12} />
      </div>

      {/* hero block — pushed to optical center */}
      <div style={{ flex: 1, display: "flex", flexDirection: "column", justifyContent: "center", marginTop: -20 }}>
        <Micro size={26} tracking="0.28em" color="#9a9a98" style={{ marginBottom: 36 }}>{data.period}</Micro>

        {variant === "aura" && (
          <div style={{ position: "relative", height: 360, marginBottom: -40 }}>
            <Sparkline accent={accent} positive={positive} w={920} h={360} />
          </div>
        )}

        <div style={{ display: "flex", alignItems: "center", gap: 28, marginTop: 230 }}>
          <TrendArrow positive={positive} accent={accent} size={84} />
          <Micro size={34} tracking="0.2em" color={accent} weight={700}>{positive ? "PROFIT" : "LOSS"}</Micro>
        </div>

        <div style={{ display: "inline-flex", flexDirection: "column", alignItems: "stretch", alignSelf: "flex-start", marginTop: 8 }}>
          <div style={{
            fontFamily: FD, fontWeight: 900, fontSize: heroFont(fmtPct(pct), 920, 240), lineHeight: 0.9,
            letterSpacing: "-0.05em", color: accent, marginTop: 8, whiteSpace: "nowrap",
            textShadow: heroShadow, fontVariantNumeric: "tabular-nums",
          }}>{fmtPct(pct)}</div>

          <div style={{ display: "flex", justifyContent: "center", marginTop: 28 }}>
            <span style={{ fontFamily: FD, fontWeight: 700, fontSize: 72, letterSpacing: "-0.03em", color: "#fff", fontVariantNumeric: "tabular-nums", whiteSpace: "nowrap" }}>{fmtSignedUSD(pnl)}</span>
          </div>
        </div>
      </div>

      {/* stats */}
      <StatPanel accent={accent} fsLabel={24} fsVal={46} pad={34}
        rows={[
          { label: "P&L %", value: fmtPct(pct), accent: true },
          { label: "Premium (Cost)", value: fmtUSD(data.entry) },
          { label: "Current Value", value: fmtUSD(data.value), accent: true },
        ]} />

      {/* footer */}
      <div style={{ display: "flex", alignItems: "flex-end", justifyContent: "space-between", marginTop: 56 }}>
        <div style={{ display: "flex", flexDirection: "column", gap: 10 }}>
          <span style={{ fontFamily: FD, fontWeight: 700, fontSize: 30, color: "#fff", letterSpacing: "-0.01em" }}>{data.username}</span>
          <Micro size={22} color="#767575" style={{ whiteSpace: "nowrap" }}>{data.date}</Micro>
        </div>
      </div>
    </div>
  );
}

// =======================================================================
// 4:3 layout (1200 × 900) — compact in-app share
// =======================================================================
function Card43({ variant, accent, positive, pct, pnl, data, useImage, glow }) {
  const heroShadow = `0 0 ${(60 * glow).toFixed(0)}px ${positive ? ACCENT.posSoft : ACCENT.negSoft}${(0.45 * glow).toFixed(3)})`;
  return (
    <div style={{ position: "absolute", inset: 0, display: "flex", flexDirection: "column", padding: 64, boxSizing: "border-box" }}>
      <div>
        <ContractChip data={data} accent={accent} fs={19} gap={13} />
      </div>

      <div style={{ flex: 1, display: "flex", alignItems: "center", gap: 76, marginTop: 0 }}>
        {/* hero left */}
        <div style={{ flex: "0 0 auto", maxWidth: 620 }}>
          <Micro size={20} tracking="0.26em" color="#9a9a98" style={{ marginBottom: 18, display: "block" }}>{data.period}</Micro>
          <div style={{ display: "flex", alignItems: "center", gap: 16, marginBottom: 6 }}>
            <TrendArrow positive={positive} accent={accent} size={48} />
            <Micro size={24} tracking="0.18em" color={accent}>{positive ? "PROFIT" : "LOSS"}</Micro>
          </div>
          <div style={{ display: "inline-flex", flexDirection: "column", alignItems: "stretch" }}>
            <div style={{ fontFamily: FD, fontWeight: 900, fontSize: heroFont(fmtPct(pct), 510, 184), lineHeight: 0.86, letterSpacing: "-0.05em", color: accent, textShadow: heroShadow, fontVariantNumeric: "tabular-nums", whiteSpace: "nowrap" }}>{fmtPct(pct)}</div>
            <div style={{ display: "flex", justifyContent: "center", marginTop: 18 }}>
              <span style={{ fontFamily: FD, fontWeight: 700, fontSize: 48, letterSpacing: "-0.03em", color: "#fff", fontVariantNumeric: "tabular-nums", whiteSpace: "nowrap" }}>{fmtSignedUSD(pnl)}</span>
            </div>
          </div>
        </div>

        {/* stats right */}
        <div style={{ flex: 1, alignSelf: "stretch", display: "flex", flexDirection: "column", justifyContent: "center" }}>
          <StatPanel accent={accent} fsLabel={20} fsVal={38} pad={26}
            rows={[
              { label: "P&L %", value: fmtPct(pct), accent: true },
              { label: "Premium", value: fmtUSD(data.entry) },
              { label: "Value", value: fmtUSD(data.value), accent: true },
            ]} />
        </div>
      </div>

      <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between" }}>
        <Micro size={22} color="#fff" tracking="0.04em" weight={700}>{data.username}</Micro>
        <Micro size={20} color="#9a9a98" tracking="0.14em">{data.date}</Micro>
      </div>
    </div>
  );
}

// =======================================================================
// Public component
// =======================================================================
function PnLCard({ variant = "terminal", format = "9x16", data, scale = 0.3, glow = 1, bgImage = false }) {
  const NATIVE = format === "4x3" ? { w: 1200, h: 900 } : { w: 1080, h: 1920 };
  const pnl = data.value - data.entry;
  const pct = (pnl / data.entry) * 100;
  const positive = pnl >= 0;
  const accent = positive ? ACCENT.pos : ACCENT.neg;

  const inner = format === "4x3"
    ? <Card43 variant={variant} accent={accent} positive={positive} pct={pct} pnl={pnl} data={data} useImage={bgImage} glow={glow} />
    : <Card916 variant={variant} accent={accent} positive={positive} pct={pct} pnl={pnl} data={data} useImage={bgImage} glow={glow} />;

  return (
    <div style={{ width: NATIVE.w * scale, height: NATIVE.h * scale, overflow: "hidden", flexShrink: 0 }}>
      <div style={{ width: NATIVE.w, height: NATIVE.h, transformOrigin: "top left", transform: `scale(${scale})`, position: "relative", background: "#0e0e0e", overflow: "hidden" }}>
        <CardBackground accent={accent} positive={positive} useImage={bgImage} glow={glow} />
        {variant === "terminal" && !bgImage && <WatermarkN accent={accent} />}
        {variant === "kinetic" && !bgImage && <HexMesh accent={accent} positive={positive} />}
        {variant === "aura" && format === "4x3" && (
          <div style={{ position: "absolute", inset: 0, opacity: 0.5 }}><Sparkline accent={accent} positive={positive} w={1200} h={900} /></div>
        )}
        {inner}
      </div>
    </div>
  );
}

Object.assign(window, { PnLCard });
