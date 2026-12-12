import React, { useCallback, useEffect, useMemo, useState } from 'react';
import {
  Home, Activity, PieChart, Wallet, Compass, Eye, EyeOff, Search, ShieldAlert, ShieldCheck, CheckCircle2,
  AlertTriangle, X, Plus, Trash2, Sparkles, ChevronRight, RefreshCw, Star, Landmark, Globe2, BarChart3, FileText,
  Layers, CalendarClock, DollarSign, Briefcase, LineChart, Lock, Unlock, MinusCircle,
} from 'lucide-react';
import * as API from './api.js';
import Console from './Console.jsx';

// Paleta de la app iOS (BrujulaApp.swift · Palette)
const C = {
  ink: '#13084E', muted: '#55578A', canvas: '#FCFCFE', paper: '#FFFFFF', line: '#D9DEE3',
  accent: '#612BFF', violet: '#6138F5', lavender: '#DED9FC', mist: '#F2F2FF', tab: '#F6F6F6', inactive: '#969696',
  pos: '#00875A', neg: '#D62245', warn: '#B45309', warnBg: '#FEF3C7', negBg: '#FFE4E9', posBg: '#E3F8EF', mint: '#00E599',
};
const CONC_LIMIT = 30;
const num = (v, d = 2) => Number(v || 0).toLocaleString('es-AR', { minimumFractionDigits: d, maximumFractionDigits: d });

const TABS = [
  { id: 'home', label: 'Inicio', icon: Home },
  { id: 'explore', label: 'Invertir', icon: Activity },
  { id: 'copilot', label: 'Copiloto', icon: Compass },
  { id: 'portfolio', label: 'Mis inversiones', icon: PieChart },
  { id: 'wallet', label: 'Mi dinero', icon: Wallet },
  { id: 'trading', label: 'Trading', icon: LineChart },
];

export default function App() {
  const [tab, setTab] = useState('home');
  const [hidden, setHidden] = useState(false);
  const [demo, setDemo] = useState(API.isDemo());
  const [health, setHealth] = useState(null);
  const [ov, setOv] = useState(null);
  const [err, setErr] = useState('');
  const [history, setHistory] = useState([]);
  const [ticket, setTicket] = useState(null); // {symbol, side}
  const [radar, setRadar] = useState(false);
  const [toasts, setToasts] = useState([]);

  useEffect(() => API.onModeChange(setDemo), []);
  const toast = useCallback((title, msg, tone = 'accent') => {
    const id = Math.random();
    setToasts((p) => [...p.slice(-2), { id, title, msg, tone }]);
    setTimeout(() => setToasts((p) => p.filter((x) => x.id !== id)), 4500);
  }, []);

  const refresh = useCallback(async () => {
    try {
      const [h, o] = await Promise.all([API.getHealth(), API.getOverview()]);
      setHealth(h); setOv(o); setErr(o.last_error || '');
      setHistory((p) => [...p, { t: (o.updated_at || '').slice(11, 19), v: o.equity_now_ars }].slice(-60));
    } catch (e) { setErr(e.message); }
  }, []);
  useEffect(() => { refresh(); const id = setInterval(refresh, 5000); return () => clearInterval(id); }, [refresh]);

  const money = (v, cur = 'ARS') => (hidden ? '$ ••••' : `${cur === 'USD' ? 'US$' : '$'} ${num(v)}`);
  const ctx = { ov, health, demo, money, hidden, history, toast, refresh, openTicket: (symbol, side = 'buy') => setTicket({ symbol, side }), goto: setTab, openRadar: () => setRadar(true) };

  return (
    <div style={{ background: C.canvas, color: C.ink, minHeight: '100vh', fontFamily: "'Inter', system-ui, sans-serif" }}>
      <header style={{ background: C.violet }} className="text-white sticky top-0 z-30">
        <div className="max-w-5xl mx-auto px-4 py-3 flex items-center justify-between gap-3">
          <div className="flex items-center gap-3">
            <div style={{ background: C.ink, border: '2px solid rgba(255,255,255,.25)' }} className="w-9 h-9 rounded-full flex items-center justify-center font-extrabold text-sm"><span style={{ color: C.mint }}>i</span>OL</div>
            <div className="leading-tight">
              <div className="font-bold">Brújula · IOL Copiloto</div>
              <div className="text-[11px] text-white/80">{demo ? 'Modo demo · datos de ejemplo' : health && health.mode !== 'mock' ? 'Simulador IOL · datos en vivo' : 'Backend local · modo demo'}</div>
            </div>
          </div>
          <div className="flex items-center gap-2">
            <button onClick={() => setHidden((h) => !h)} aria-label={hidden ? 'Mostrar montos' : 'Ocultar montos'} className="p-2.5 rounded-full bg-white/15 hover:bg-white/25">{hidden ? <EyeOff size={18} /> : <Eye size={18} />}</button>
            <button onClick={refresh} aria-label="Actualizar" className="p-2.5 rounded-full bg-white/15 hover:bg-white/25"><RefreshCw size={18} /></button>
          </div>
        </div>
        <nav className="max-w-5xl mx-auto px-2 flex overflow-x-auto" aria-label="Secciones">
          {TABS.map(({ id, label, icon: I }) => (
            <button key={id} onClick={() => setTab(id)} aria-current={tab === id ? 'page' : undefined}
              className={`flex items-center gap-1.5 px-3.5 py-2.5 text-sm font-medium whitespace-nowrap border-b-2 ${tab === id ? 'border-white text-white' : 'border-transparent text-white/70 hover:text-white'}`}>
              <I size={16} />{label}
            </button>
          ))}
        </nav>
      </header>

      {demo && (
        <div style={{ background: C.warnBg, color: C.warn }} className="text-xs text-center px-4 py-2">
          Modo demo: no hay conexión con el backend, así que las operaciones corren en un broker simulado dentro del navegador.
          {['localhost', '127.0.0.1'].includes(window.location.hostname) && <button onClick={() => { API.retryBackend(); refresh(); }} className="underline ml-2 font-semibold">Reintentar backend</button>}
        </div>
      )}
      {!demo && err && <div style={{ background: C.negBg, color: C.neg }} className="text-xs text-center px-4 py-2">Backend: {err}</div>}

      {tab === 'trading' ? <Console embedded /> : (
        <main className="max-w-5xl mx-auto px-4 py-6">
          {tab === 'home' && <HomeScreen {...ctx} />}
          {tab === 'explore' && <ExploreScreen {...ctx} />}
          {tab === 'copilot' && <CopilotTabs {...ctx} />}
          {tab === 'portfolio' && <PortfolioScreen {...ctx} />}
          {tab === 'wallet' && <WalletScreen {...ctx} />}
        </main>
      )}

      {ticket && <TicketModal {...ctx} initial={ticket} onClose={() => setTicket(null)} />}
      {radar && <RadarModal money={money} onClose={() => setRadar(false)} />}

      <div className="fixed bottom-4 right-4 z-50 flex flex-col gap-2 w-80 max-w-[calc(100vw-2rem)]" aria-live="polite">
        {toasts.map((x) => (
          <div key={x.id} style={{ background: C.paper, borderLeft: `4px solid ${C[x.tone] || C.accent}` }} className="p-3.5 rounded-xl shadow-lg text-sm">
            <div style={{ color: C[x.tone] || C.accent }} className="font-bold text-xs uppercase tracking-wide">{x.title}</div>
            <div className="mt-0.5">{x.msg}</div>
          </div>
        ))}
      </div>
    </div>
  );
}

// ============================================================================ piezas comunes
const Panel = ({ children, className = '', style }) => <section style={{ background: C.paper, border: `1px solid ${C.line}`, ...style }} className={`rounded-2xl p-5 shadow-sm ${className}`}>{children}</section>;
const H = ({ children, sub }) => <div className="mb-3"><h2 className="text-lg font-bold">{children}</h2>{sub && <p style={{ color: C.muted }} className="text-sm">{sub}</p>}</div>;
const Muted = ({ children, className = '' }) => <span style={{ color: C.muted }} className={className}>{children}</span>;
const Btn = ({ children, onClick, disabled, kind = 'primary', className = '' }) => (
  <button onClick={onClick} disabled={disabled}
    style={kind === 'primary' ? { background: disabled ? C.line : C.accent, color: disabled ? C.inactive : '#fff' } : { border: `1px solid ${C.accent}`, color: C.accent }}
    className={`min-h-[44px] px-5 rounded-full font-semibold text-sm ${disabled ? 'cursor-not-allowed' : ''} ${className}`}>{children}</button>
);
const Empty = ({ icon: I = Search, title, text }) => (
  <div className="text-center py-8"><I className="mx-auto mb-2" size={28} style={{ color: C.inactive }} /><div className="font-semibold">{title}</div>{text && <Muted className="text-sm">{text}</Muted>}</div>
);

function weightsOf(ov) {
  const eq = ov?.equity_now_ars || 0;
  return (ov?.positions || []).map((p) => ({ ...p, weight: eq ? (p.value_ars / eq) * 100 : 0 })).sort((a, b) => b.weight - a.weight);
}

// ============================================================================ INICIO
function HomeScreen({ ov, money, history, goto, hidden, openRadar }) {
  const [cur, setCur] = useState('ARS');
  const [rd] = useLoad(API.getRadar, 30000);
  const mep = ov?.usd_valued_at_mep || 0;
  const total = cur === 'ARS' ? ov?.equity_now_ars : mep ? (ov?.equity_now_ars || 0) / mep : 0;
  const vals = history.map((h) => h.v);
  const best = rd?.opportunities?.[0];
  const Tile = ({ icon: I, title, code, value }) => (
    <div style={{ background: C.paper, border: `1px solid ${C.line}` }} className="rounded-2xl p-4">
      <div className="flex items-center justify-between"><span style={{ background: C.mist, color: C.accent }} className="p-2 rounded-xl"><I size={16} /></span><span style={{ color: C.muted }} className="text-[10px] font-bold tracking-widest">{code}</span></div>
      <Muted className="text-xs block mt-3">{title}</Muted>
      <div className="text-lg font-bold tabular-nums">{value}</div>
    </div>
  );
  return (
    <div className="grid gap-5">
      <div className="flex items-end justify-between gap-3 flex-wrap">
        <h1 className="text-3xl font-bold tracking-tight">Vista general</h1>
        <button onClick={() => goto('explore')} style={{ background: C.tab, color: C.muted }} className="flex items-center gap-2 px-4 py-2.5 rounded-full text-sm"><Search size={16} />Buscar una inversión</button>
      </div>
      <Panel>
        <div className="flex items-center justify-between flex-wrap gap-2">
          <div><Muted className="text-xs font-bold tracking-widest uppercase">Balance</Muted><div className="font-semibold">Patrimonio total</div></div>
          <label className="text-sm"><Muted>Expresado en </Muted>
            <select value={cur} onChange={(e) => setCur(e.target.value)} style={{ color: C.accent }} className="font-semibold bg-transparent">
              <option value="ARS">Pesos</option><option value="USD">Dólares</option>
            </select></label>
        </div>
        <div className="text-4xl font-bold mt-2 tabular-nums">{ov ? money(total, cur) : '—'}</div>
        <div className="text-sm mt-1"><Muted>Resultado del día = </Muted>
          <b style={{ color: (ov?.pnl_ars || 0) >= 0 ? C.pos : C.neg }}>{money(ov?.pnl_ars || 0)} ({num(ov?.pnl_pct || 0)}%)</b></div>
      </Panel>
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        <Tile icon={Wallet} title="Disponible inmediato" code="ARS / T0" value={money(ov?.cash?.t0 || 0)} />
        <Tile icon={DollarSign} title="Saldo en dólares" code="USD" value={money(ov?.cash?.usd || 0, 'USD')} />
        <Tile icon={CalendarClock} title="Próxima liquidación" code="ARS / T1" value={money(ov?.cash?.t1 || 0)} />
        <Tile icon={Layers} title="Activos en cartera" code="TENENCIAS" value={String((ov?.positions || []).length)} />
      </div>
      <div className="grid gap-5 md:grid-cols-2">
        <Panel style={{ background: C.mist }}>
          <div className="flex items-center gap-2 font-bold" style={{ color: C.accent }}><Compass size={18} />Tu próxima decisión</div>
          <p className="text-sm mt-2 leading-relaxed">Prepará y revisá una operación con el Copiloto. Te muestra los riesgos y <b>no envía nada sin tu confirmación</b>.</p>
          <Btn onClick={() => goto('copilot')} className="mt-3">Abrir el Copiloto</Btn>
        </Panel>
        <Panel>
          <div className="flex items-center gap-2 font-bold"><DollarSign size={18} color={C.accent} />Radar de dólar</div>
          {best ? (
            <p className="text-sm mt-2">Rulo estimado <b style={{ color: best.profitable ? C.pos : C.neg }}>{best.net_pct >= 0 ? '+' : ''}{num(best.net_pct)}% neto</b> · comprar vía {best.buy_via}, vender vía {best.sell_via}.{!best.profitable && <Muted> Hoy no conviene.</Muted>}</p>
          ) : <Muted className="text-sm block mt-2">Buscando la puerta más barata para tus dólares…</Muted>}
          <button onClick={openRadar} style={{ color: C.accent }} className="mt-3 text-sm font-semibold inline-flex items-center gap-1">Ver radar<ChevronRight size={16} /></button>
        </Panel>
      </div>
      <Panel>
        <H sub="Patrimonio muestreado cada 5 segundos durante esta sesión.">Evolución de mi cuenta</H>
        <Spark values={vals} hidden={hidden} money={money} />
      </Panel>
    </div>
  );
}

function Spark({ values, hidden, money }) {
  if (values.length < 2) return <Muted className="text-sm">Juntando datos… aparece en unos segundos.</Muted>;
  const lo = Math.min(...values), hi = Math.max(...values), span = hi - lo || hi * 0.002 || 1;
  const W = 400, Hh = 120;
  const pts = values.map((v, i) => `${(i / (values.length - 1)) * W},${Hh - 8 - ((v - lo) / span) * (Hh - 16)}`).join(' ');
  return (
    <div>
      <svg viewBox={`0 0 ${W} ${Hh}`} className="w-full h-32" role="img" aria-label="Evolución del patrimonio">
        <polyline points={pts} fill="none" stroke={C.accent} strokeWidth="2.5" strokeLinejoin="round" />
      </svg>
      <div className="flex justify-between text-xs"><Muted>Mín. {hidden ? '••••' : money(lo)}</Muted><Muted>Máx. {hidden ? '••••' : money(hi)}</Muted></div>
    </div>
  );
}

// ============================================================================ INVERTIR
const PRODUCTS = [
  { id: 'cedears', title: 'CEDEARs', icon: Globe2, text: 'Acciones del exterior en pesos.', ex: ['SPY', 'AAPL', 'NVDA', 'MSFT', 'MELI', 'KO'] },
  { id: 'acciones', title: 'Acciones', icon: BarChart3, text: 'Empresas argentinas en BYMA.', ex: ['GGAL', 'YPFD', 'PAMP', 'BMA'] },
  { id: 'bonos', title: 'Bonos', icon: Landmark, text: 'Renta fija soberana. Cotizan cada 100 VN.', ex: ['AL30'] },
  { id: 'fci', title: 'Fondos comunes de inversión', icon: Layers, text: 'Carteras administradas por profesionales.', soon: true },
  { id: 'cauciones', title: 'Cauciones', icon: CalendarClock, text: 'Colocá tu efectivo a plazo corto.', soon: true },
  { id: 'mep', title: 'Dólar MEP simple', icon: DollarSign, text: 'Comprá dólares con bonos.', soon: true },
  { id: 'letras', title: 'Letras', icon: FileText, text: 'Instrumentos de corto plazo del Tesoro.', soon: true },
  { id: 'portafolio', title: 'Portafolio Simple', icon: Briefcase, text: 'Packs listos para empezar.', soon: true },
];

function ExploreScreen({ ov, openTicket, openRadar }) {
  const [q, setQ] = useState('');
  const [open, setOpen] = useState(null);
  const [fav, setFav] = useState(() => { try { return JSON.parse(localStorage.getItem('brujula-fav') || '[]'); } catch { return []; } });
  const toggleFav = (s) => { const n = fav.includes(s) ? fav.filter((x) => x !== s) : [...fav, s]; setFav(n); try { localStorage.setItem('brujula-fav', JSON.stringify(n)); } catch { /* sin storage */ } };
  const all = [...new Set(PRODUCTS.flatMap((p) => p.ex || []).concat((ov?.positions || []).map((p) => p.symbol)))];
  const hits = q ? all.filter((s) => s.toLowerCase().includes(q.toLowerCase())) : [];
  const prod = PRODUCTS.find((p) => p.id === open);
  const Row = ({ s }) => {
    const pos = ov?.positions?.find((p) => p.symbol === s);
    return (
      <div style={{ borderBottom: `1px solid ${C.line}` }} className="flex items-center justify-between gap-3 py-3">
        <div className="flex items-center gap-3">
          <button onClick={() => toggleFav(s)} aria-label={fav.includes(s) ? `Quitar ${s} de favoritos` : `Agregar ${s} a favoritos`}><Star size={18} fill={fav.includes(s) ? C.accent : 'none'} color={fav.includes(s) ? C.accent : C.inactive} /></button>
          <div><div className="font-semibold">{s}</div><Muted className="text-xs">{pos ? `En cartera · ${num(pos.quantity, 0)} u.` : 'Sin tenencia'}</Muted></div>
        </div>
        <div className="flex gap-2">
          <Btn kind="ghost" onClick={() => openTicket(s, 'buy')}>Comprar</Btn>
          {pos && <Btn kind="ghost" onClick={() => openTicket(s, 'sell')}>Vender</Btn>}
        </div>
      </div>
    );
  };
  return (
    <div className="grid gap-5">
      <label style={{ background: C.tab }} className="flex items-center gap-2 px-4 py-3 rounded-full"><Search size={16} color={C.muted} />
        <input value={q} onChange={(e) => setQ(e.target.value.toUpperCase())} placeholder="Buscar por nombre o símbolo" aria-label="Buscar activo" className="bg-transparent outline-none flex-1 text-sm" /></label>
      {q && <Panel><H>Resultados</H>{hits.length ? hits.map((s) => <Row key={s} s={s} />) : (
        <div className="flex items-center justify-between gap-3"><Muted className="text-sm">No está en la lista. Podés intentar operarlo igual.</Muted><Btn kind="ghost" onClick={() => openTicket(q, 'buy')}>Operar {q}</Btn></div>)}</Panel>}
      <MarketMovers openTicket={openTicket} />
      <button onClick={openRadar} style={{ background: C.paper, border: `1px solid ${C.line}` }} className="rounded-2xl p-4 text-left flex items-center gap-3 hover:shadow-md">
        <div style={{ background: C.mist, color: C.accent }} className="p-2.5 rounded-xl"><DollarSign size={20} /></div>
        <div className="flex-1"><div className="font-semibold">Radar de dólar</div><Muted className="text-sm">La puerta más barata para comprar o vender dólares.</Muted></div>
        <ChevronRight size={18} color={C.inactive} />
      </button>
      <Panel>
        <H sub="Accedé rápido a los activos que más te interesan.">Favoritos</H>
        {fav.length ? fav.map((s) => <Row key={s} s={s} />) : <Muted className="text-sm">Tocá la estrella de un activo para agregarlo.</Muted>}
      </Panel>
      {prod ? (
        <Panel>
          <button onClick={() => setOpen(null)} style={{ color: C.accent }} className="text-sm font-semibold mb-2">← Todos los productos</button>
          <H sub={prod.text}>{prod.title}</H>
          {prod.soon ? <Empty icon={prod.icon} title="Próximamente" text="El backend todavía no expone este producto." /> : prod.ex.map((s) => <Row key={s} s={s} />)}
        </Panel>
      ) : (
        <div className="grid gap-3 sm:grid-cols-2">
          {PRODUCTS.map(({ id, title, icon: I, text, soon }) => (
            <button key={id} onClick={() => setOpen(id)} style={{ background: C.paper, border: `1px solid ${C.line}` }} className="rounded-2xl p-4 text-left flex items-start gap-3 hover:shadow-md">
              <div style={{ background: C.mist, color: C.accent }} className="p-2.5 rounded-xl"><I size={20} /></div>
              <div className="flex-1"><div className="font-semibold flex items-center gap-2">{title}{soon && <span style={{ background: C.tab, color: C.muted }} className="text-[10px] px-2 py-0.5 rounded-full">Próximamente</span>}</div><Muted className="text-sm">{text}</Muted></div>
              <ChevronRight size={18} color={C.inactive} />
            </button>
          ))}
        </div>
      )}
    </div>
  );
}

// ============================================================================ COPILOTO · Aporte mensual (el producto)
// Nombres para mostrar. Precios, disponibilidad y variación salen siempre del backend (API de IOL).
const NAMES = {
  AAPL: 'Apple', MSFT: 'Microsoft', GOOGL: 'Alphabet (Google)', AMZN: 'Amazon', NVDA: 'NVIDIA', META: 'Meta Platforms', TSLA: 'Tesla',
  SPY: 'SPDR S&P 500', QQQ: 'Invesco Nasdaq 100', DIA: 'SPDR Dow Jones', EWZ: 'iShares Brasil', AMD: 'AMD', MELI: 'Mercado Libre', NU: 'Nu Holdings',
  BABA: 'Alibaba', KO: 'Coca-Cola', WMT: 'Walmart', GLD: 'SPDR Gold', GGAL: 'Grupo Fin. Galicia', YPFD: 'YPF', PAMP: 'Pampa Energía', BMA: 'Banco Macro',
  BBAR: 'BBVA Argentina', SUPV: 'Grupo Supervielle', TXAR: 'Ternium Argentina', ALUA: 'Aluar', CEPU: 'Central Puerto', TGSU2: 'Transp. Gas del Sur',
  VIST: 'Vista Energy', LOMA: 'Loma Negra', TECO2: 'Telecom Argentina', BYMA: 'BYMA', COME: 'Soc. Comercial del Plata', CRES: 'Cresud', EDN: 'Edenor',
  IRSA: 'IRSA', METR: 'Metrogas', TGNO4: 'Transp. Gas del Norte', TRAN: 'Transener', VALO: 'Grupo Valores', AL30: 'Bonar 2030', GD30: 'Global 2030',
  AL29: 'Bonar 2029', AL35: 'Bonar 2035', AE38: 'Bonar 2038', AL41: 'Bonar 2041', GD29: 'Global 2029', GD35: 'Global 2035', GD38: 'Global 2038', GD41: 'Global 2041', GD46: 'Global 2046',
};
const PACKS = [
  { id: 'mag7', name: 'Los 7 Magníficos', text: 'Las 7 tecnológicas que más pesan en el S&P 500.', symbols: ['AAPL', 'MSFT', 'GOOGL', 'AMZN', 'NVDA', 'META', 'TSLA'] },
  { id: 'mixta', name: 'Mixta 60/40', text: 'Mundo y Argentina: 60% S&P 500, 40% acciones locales.', weights: { SPY: 60, YPFD: 20, GGAL: 20 } },
  { id: 'indices', name: 'Índices de EE.UU.', text: 'El mercado americano completo en tres ETF.', symbols: ['SPY', 'QQQ', 'DIA'] },
  { id: 'merval', name: 'Líderes del Merval', text: 'Las acciones argentinas más operadas.', symbols: ['GGAL', 'YPFD', 'PAMP', 'BMA', 'TXAR', 'ALUA'] },
  { id: 'energia', name: 'Energía argentina', text: 'Petróleo, gas y generación: Vaca Muerta y más.', symbols: ['YPFD', 'VIST', 'PAMP', 'TGSU2', 'CEPU'] },
  { id: 'bancos', name: 'Bancos argentinos', text: 'El sector financiero local.', symbols: ['GGAL', 'BMA', 'BBAR', 'SUPV'] },
  { id: 'defensiva', name: 'Defensiva', text: 'Consumo masivo y oro para momentos de volatilidad.', symbols: ['KO', 'WMT', 'GLD'] },
  { id: 'latam', name: 'Tecnología latina', text: 'Comercio y finanzas digitales de la región.', symbols: ['MELI', 'NU'] },
];

// Reparte 100 en enteros por mayor resto.
function largestRemainder(values, total) {
  const sum = values.reduce((a, b) => a + b, 0);
  if (!sum) { const base = Math.floor(total / values.length); return values.map((_, i) => base + (i < total - base * values.length ? 1 : 0)); }
  const raw = values.map((v) => (v / sum) * total);
  const out = raw.map(Math.floor);
  let rest = total - out.reduce((a, b) => a + b, 0);
  raw.map((v, i) => [v - Math.floor(v), i]).sort((a, b) => b[0] - a[0]).forEach(([, i]) => { if (rest > 0) { out[i] += 1; rest -= 1; } });
  return out;
}

// Mueve un slider: los demás activos sin candado absorben la diferencia en proporción, y el total nunca pasa de 100.
function rebalance(rows, i, value) {
  const lockedOthers = rows.reduce((a, r, j) => a + (j !== i && r.locked ? r.pct : 0), 0);
  const free = rows.map((r, j) => j !== i && !r.locked);
  const freeIdx = free.map((f, j) => (f ? j : -1)).filter((j) => j >= 0);
  let v = Math.max(0, Math.min(100 - lockedOthers, Math.round(Number(value) || 0)));
  if (!freeIdx.length) {
    const others = rows.reduce((a, r, j) => a + (j !== i ? r.pct : 0), 0);
    v = Math.min(v, 100 - others);
    return rows.map((r, j) => (j === i ? { ...r, pct: v } : r));
  }
  const share = largestRemainder(freeIdx.map((j) => rows[j].pct), 100 - lockedOthers - v);
  return rows.map((r, j) => (j === i ? { ...r, pct: v } : free[j] ? { ...r, pct: share[freeIdx.indexOf(j)] } : r));
}

function AssetPicker({ onPick, onClose, exclude }) {
  const [d, e] = useLoad(API.getMovers, 20000);
  const [q, setQ] = useState('');
  const [kind, setKind] = useState('todos');
  const rows = (d?.rows || []).filter((r) => !exclude.includes(r.symbol))
    .filter((r) => kind === 'todos' || r.kind === kind)
    .filter((r) => !q || r.symbol.includes(q.toUpperCase()) || (NAMES[r.symbol] || '').toLowerCase().includes(q.toLowerCase()));
  return (
    <div className="fixed inset-0 z-40 bg-[#13084E]/60 backdrop-blur-sm flex items-end sm:items-center justify-center p-0 sm:p-4" role="dialog" aria-modal="true" aria-label="Agregá un activo">
      <div style={{ background: C.paper }} className="w-full sm:max-w-lg rounded-t-3xl sm:rounded-3xl p-5 max-h-[85vh] flex flex-col">
        <div className="flex items-center justify-between mb-1"><h2 className="text-lg font-bold">Agregá un activo</h2><button onClick={onClose} aria-label="Cerrar"><X /></button></div>
        <Muted className="text-xs">Cotizaciones de IOL{d ? ` · actualizado ${d.updated_at}` : ''}</Muted>
        <input autoFocus value={q} onChange={(ev) => setQ(ev.target.value)} placeholder="Buscar por nombre o símbolo" aria-label="Buscar activo" style={{ background: C.tab }} className="w-full px-4 py-2.5 rounded-full text-sm outline-none mt-3" />
        <div className="flex gap-2 mt-2 flex-wrap">
          {[['todos', 'Todos'], ['cedear', 'CEDEARs'], ['acción', 'Acciones'], ['bono', 'Bonos']].map(([k, l]) => (
            <button key={k} onClick={() => setKind(k)} style={kind === k ? { background: C.accent, color: '#fff' } : { background: C.mist, color: C.accent }} className="text-xs font-semibold px-3 py-1.5 rounded-full">{l}</button>
          ))}
        </div>
        <div className="overflow-y-auto mt-2 -mx-1 px-1">
          {e && <p style={{ color: C.neg }} className="text-sm py-3">{e}</p>}
          {!d && !e && <Muted className="text-sm block py-3">Cargando cotizaciones…</Muted>}
          {d && !rows.length && <Muted className="text-sm block py-3">Sin activos para esta búsqueda.</Muted>}
          {rows.map((r) => (
            <button key={r.symbol} onClick={() => onPick(r.symbol)} style={{ borderBottom: `1px solid ${C.line}` }} className="w-full flex items-center justify-between gap-3 py-3 text-left hover:bg-[#F2F2FF] px-1 rounded">
              <div><div className="font-semibold">{r.symbol}</div><Muted className="text-xs">{NAMES[r.symbol] || r.kind}{!r.live ? ' · cotización anterior' : ''}</Muted></div>
              <div className="text-right"><div className="text-sm font-semibold tabular-nums">$ {num(r.last)}</div>
                <div style={{ color: r.day_change_pct >= 0 ? C.pos : C.neg }} className="text-xs font-semibold">{r.day_change_pct >= 0 ? '+' : ''}{num(r.day_change_pct)}%</div></div>
            </button>
          ))}
        </div>
      </div>
    </div>
  );
}

function CopilotScreen({ ov, money, toast, refresh, hidden }) {
  const [market] = useLoad(API.getMovers, 30000);
  const quotes = useMemo(() => Object.fromEntries((market?.rows || []).map((r) => [r.symbol, r])), [market]);
  const [amount, setAmount] = useState(500000);
  const [rows, setRows] = useState([]);
  const [packId, setPackId] = useState(null);
  const [picker, setPicker] = useState(false);
  const [plan, setPlan] = useState(null);
  const [busy, setBusy] = useState(false);
  const [ack, setAck] = useState(false);
  const [left, setLeft] = useState(0);
  const [results, setResults] = useState(null);
  const [openIdx, setOpenIdx] = useState(0);
  const sum = rows.reduce((a, r) => a + r.pct, 0);
  const valid = rows.length > 0 && sum === 100 && Number(amount) > 0;

  useEffect(() => { if (!plan) return undefined; const id = setInterval(() => setLeft((s) => Math.max(0, s - 1)), 1000); return () => clearInterval(id); }, [plan]);
  const touch = () => { setPlan(null); setResults(null); };

  const packInfo = (p) => {
    const syms = p.weights ? Object.keys(p.weights) : p.symbols;
    const available = syms.filter((s) => quotes[s]);
    const w = p.weights ? available.map((s) => p.weights[s]) : available.map(() => 1);
    const tw = w.reduce((a, b) => a + b, 0);
    const change = tw ? available.reduce((a, s, i) => a + (quotes[s].day_change_pct || 0) * w[i], 0) / tw : 0;
    return { syms, available, missing: syms.filter((s) => !quotes[s]), w, change };
  };
  const usePack = (p) => {
    const info = packInfo(p);
    if (!info.available.length) { toast('PACK NO DISPONIBLE', 'Ninguno de sus activos cotiza ahora en IOL.', 'neg'); return; }
    const pcts = largestRemainder(info.w, 100);
    setRows(info.available.map((symbol, i) => ({ symbol, pct: pcts[i], locked: false })));
    setPackId(p.id); touch();
    if (info.missing.length) toast('PACK AJUSTADO', `${info.missing.join(', ')} no cotiza ahora en IOL y quedó afuera.`, 'warn');
  };
  const addAsset = (symbol) => {
    setPicker(false); setPackId(null); touch();
    setRows((prev) => {
      const next = [...prev, { symbol, pct: 0, locked: false }];
      if (prev.length === 0) return [{ symbol, pct: 100, locked: false }];
      const freePrev = next.slice(0, -1).filter((r) => !r.locked);
      return freePrev.length ? rebalance(next, next.length - 1, Math.floor(100 / next.length)) : next;
    });
  };
  const setPct = (i, v) => { setRows((prev) => rebalance(prev, i, v)); setPackId(null); touch(); };
  const toggleLock = (i) => setRows((prev) => prev.map((r, j) => (j === i ? { ...r, locked: !r.locked } : r)));
  const remove = (i) => { setRows((prev) => { const rest = prev.filter((_, j) => j !== i); if (!rest.length) return rest; const free = rest.map((r, j) => (!r.locked ? j : -1)).filter((j) => j >= 0); if (!free.length) return rest; const locked = rest.reduce((a, r) => a + (r.locked ? r.pct : 0), 0); const share = largestRemainder(free.map((j) => rest[j].pct), 100 - locked); return rest.map((r, j) => (r.locked ? r : { ...r, pct: share[free.indexOf(j)] })); }); setPackId(null); touch(); };
  const equalize = () => { const pcts = largestRemainder(rows.map(() => 1), 100); setRows(rows.map((r, i) => ({ ...r, pct: pcts[i], locked: false }))); touch(); };

  const review = async () => {
    setBusy(true); setResults(null); setAck(false);
    const out = [];
    for (const r of rows.filter((x) => x.pct > 0)) {
      const amt = Math.floor((Number(amount) * r.pct) / 100);
      try { out.push({ row: r, amt, p: await API.propose(r.symbol, 'buy', amt) }); } catch (e) { out.push({ row: r, amt, error: e.message }); }
    }
    setPlan({ props: out }); setLeft(60); setOpenIdx(0); setBusy(false);
  };
  const run = async () => {
    setBusy(true);
    const res = [];
    for (const x of plan.props) {
      if (!x.p || !x.p.can_execute) continue;
      try { const r = await API.execute(x.p.proposal_id); const o = r.orders?.[0] || {}; res.push({ ok: true, text: `#${o.order_id} · ${o.symbol} · ${o.filled_quantity}/${o.quantity} · ${o.status}` }); }
      catch (e) { res.push({ ok: false, text: `${x.row.symbol}: ${e.message}` }); }
    }
    setResults(res); setPlan(null); setBusy(false); refresh();
    toast('COMPRA CONCRETADA', `${res.filter((r) => r.ok).length} de ${res.length} órdenes ejecutadas.`, res.every((r) => r.ok) ? 'pos' : 'warn');
  };

  // Abogado del Diablo del plan completo
  const analysis = useMemo(() => {
    if (!plan || !ov) return null;
    const eq = ov.equity_now_ars || 0;
    const ok = plan.props.filter((x) => x.p?.can_execute && x.p.orders[0].status === 'ok');
    const invested = ok.reduce((a, x) => a + (x.p.orders[0].amount_ars || 0), 0);
    const change = Number(amount) - invested;
    const be = ok[0]?.p.breakeven_pct || 1.2;
    const fees = invested * (be / 200);
    const after = {};
    (ov.positions || []).forEach((p) => { after[p.symbol] = p.value_ars; });
    ok.forEach((x) => { const o = x.p.orders[0]; after[o.symbol] = (after[o.symbol] || 0) + o.amount_ars; });
    const ranked = Object.entries(after).map(([s, v]) => ({ s, w: eq ? (v / eq) * 100 : 0, v })).sort((a, b) => b.w - a.w);
    const top = ranked[0];
    const warnings = [];
    if (top && top.w > CONC_LIMIT) warnings.push({ level: 2, title: 'Concentración', text: `${top.s} pasaría a pesar ${num(top.w, 1)}% de tu patrimonio, por encima del ${CONC_LIMIT}%.` });
    const cashAfter = (ov.cash?.t0 || 0) - invested - fees;
    if (cashAfter < 0) warnings.push({ level: 2, title: 'Liquidez', text: `Te faltarían ${money(-cashAfter)} de efectivo en T0 para cubrir las compras.` });
    else if (eq && cashAfter / eq < 0.05) warnings.push({ level: 1, title: 'Liquidez', text: `Después del aporte te quedaría ${num((cashAfter / eq) * 100, 1)}% del patrimonio en efectivo.` });
    if (change > Number(amount) * 0.05) warnings.push({ level: 1, title: 'Vuelto', text: `${money(change)} no alcanzan para otra unidad entera y quedarían sin invertir.` });
    const tiny = plan.props.filter((x) => x.p?.can_execute && x.amt < Number(amount) * 0.05);
    if (tiny.length) warnings.push({ level: 1, title: 'Posiciones muy chicas', text: `${tiny.map((x) => x.row.symbol).join(', ')} recibe menos del 5% del aporte: las comisiones pesan más.` });
    plan.props.filter((x) => !(x.p?.can_execute && x.p.orders[0].status === 'ok')).forEach((x) => warnings.push({ level: 2, title: `${x.row.symbol} no se puede comprar`, text: x.error || x.p?.orders?.[0]?.reason || 'No pasó los controles.' }));
    plan.props.forEach((x) => (x.p?.checks || []).forEach((c) => warnings.push({ level: c.level === 'red' ? 2 : 1, title: `${x.row.symbol} · ${c.title}`, text: c.detail })));
    warnings.push({ level: 0, title: 'Costo de operar', text: `Comisiones estimadas ${money(fees)}. Cada activo tiene que subir cerca de ${num(be, 1)}% para cubrir comprar y vender.` });
    const level = warnings.some((w) => w.level === 2) ? 2 : warnings.some((w) => w.level === 1) ? 1 : 0;
    const question = top ? `Si ${top.s} cae 15% en un mes, tu cartera perdería ${hidden ? '••••' : money(top.v * 0.15)} solo por esa posición. ¿Seguís con este plan o lo repartís distinto?` : '¿Estás de acuerdo con este reparto?';
    return { ok, invested, change, warnings, level, question, ranked, short: cashAfter < 0 };
  }, [plan, ov, amount, money, hidden]);
  const sem = analysis ? [['Adelante', C.pos, C.posBg], ['Revisar', C.warn, C.warnBg], ['Frená', C.neg, C.negBg]][analysis.level] : null;
  const pack = PACKS.find((p) => p.id === packId);

  return (
    <div className="grid gap-5">
      <Panel>
        <label className="block font-semibold mb-2" htmlFor="aporte">Aporte del mes (ARS)</label>
        <input id="aporte" type="number" min="1" step="1000" value={amount} onChange={(e) => { setAmount(e.target.value); touch(); }} placeholder="Aporte del mes (ARS)" style={{ border: `1px solid ${C.line}` }} className="w-full px-4 py-3 rounded-xl text-lg font-semibold tabular-nums outline-none" />
        <Muted className="text-xs block mt-1">Disponible T0: {money(ov?.cash?.t0 || 0)}</Muted>

        <div className="font-bold text-lg mt-5 mb-2">Empezá con un pack</div>
        <div className="flex gap-3 overflow-x-auto pb-2 -mx-1 px-1 snap-x">
          {PACKS.map((p) => {
            const info = packInfo(p);
            const sel = packId === p.id;
            return (
              <div key={p.id} style={{ background: C.mist, border: `1.5px solid ${sel ? C.accent : 'transparent'}` }} className="snap-start shrink-0 w-64 rounded-2xl p-4 flex flex-col">
                <div className="font-bold">{p.name}</div>
                <Muted className="text-xs mt-1">{p.text}</Muted>
                <div className="text-xs mt-2 font-medium">{p.weights ? Object.entries(p.weights).map(([s, w]) => `${s} ${w}%`).join(' · ') : info.syms.join(' · ')}</div>
                {market && <div className="text-xs mt-1">Variación de hoy <b style={{ color: info.change >= 0 ? C.pos : C.neg }}>{info.change >= 0 ? '+' : ''}{num(info.change)}%</b></div>}
                {market && info.missing.length > 0 && <div style={{ color: C.warn }} className="text-xs mt-1">Sin cotización: {info.missing.join(', ')}</div>}
                <Muted className="text-[11px] mt-2">Ejemplo editable. No es una recomendación de inversión.</Muted>
                <button onClick={() => usePack(p)} disabled={!market} style={{ background: C.lavender, color: C.ink }} className="mt-3 self-start px-4 py-2 rounded-full text-sm font-semibold">{sel ? 'Pack aplicado' : 'Usar este pack'}</button>
              </div>
            );
          })}
        </div>

        {rows.length > 0 && <div className="font-semibold mt-4 mb-1">{pack ? `Detalle · ${pack.name}` : 'Tu reparto'}</div>}
        <div className="space-y-3">
          {rows.map((r, i) => {
            const q = quotes[r.symbol];
            return (
              <div key={r.symbol} style={{ borderBottom: `1px solid ${C.line}` }} className="pb-3">
                <div className="flex items-center justify-between gap-2">
                  <div><div className="font-bold">{r.symbol}</div><Muted className="text-xs">{NAMES[r.symbol] || ''}{q ? ` · $ ${num(q.last)}` : ''}</Muted></div>
                  <div className="flex items-center gap-1">
                    <input type="number" min="0" max="100" value={r.pct} onChange={(e) => setPct(i, e.target.value)} aria-label={`Porcentaje de ${r.symbol}`} style={{ border: `1px solid ${C.line}` }} className="w-16 px-2 py-1.5 rounded-lg text-right font-semibold tabular-nums outline-none" />
                    <span className="font-semibold mr-1">%</span>
                    <button onClick={() => toggleLock(i)} aria-label={r.locked ? `Desbloquear ${r.symbol}` : `Bloquear ${r.symbol}`} title={r.locked ? 'Bloqueado: no se ajusta solo' : 'Se ajusta solo'} className="p-2 rounded-full hover:bg-[#F2F2FF]">{r.locked ? <Lock size={17} color={C.accent} /> : <Unlock size={17} color={C.muted} />}</button>
                    <button onClick={() => remove(i)} aria-label={`Quitar ${r.symbol}`} className="p-2 rounded-full hover:bg-[#F2F2FF]"><MinusCircle size={17} color={C.muted} /></button>
                  </div>
                </div>
                <input type="range" min="0" max="100" value={r.pct} disabled={r.locked} onChange={(e) => setPct(i, e.target.value)} aria-label={`Ajustar ${r.symbol}`} className="w-full mt-2 accent-[#612BFF]" />
                <Muted className="text-xs">{money((Number(amount) * r.pct) / 100)} de tu aporte</Muted>
              </div>
            );
          })}
        </div>
        <div className="flex items-center justify-between mt-3 flex-wrap gap-2">
          <div className="flex gap-4">
            <button onClick={() => setPicker(true)} style={{ color: C.ink }} className="text-base font-medium inline-flex items-center gap-2"><Plus size={20} />Agregá un activo</button>
            {rows.length > 1 && <button onClick={equalize} style={{ color: C.accent }} className="text-sm font-semibold">Repartir igual</button>}
          </div>
          {rows.length > 0 && <span style={{ color: sum === 100 ? C.pos : C.neg }} className="text-sm font-semibold">Total asignado {sum}%</span>}
        </div>
        <Btn onClick={review} disabled={!valid || busy} className="w-full mt-5">{busy && !plan ? 'Calculando…' : 'Calcular simulación'}</Btn>
      </Panel>

      {results && (
        <Panel>
          <H>Resultado de la compra</H>
          {results.map((r, i) => <div key={i} className="text-sm flex items-center gap-2 py-1" style={{ color: r.ok ? C.pos : C.neg }}>{r.ok ? <CheckCircle2 size={16} /> : <AlertTriangle size={16} />}{r.text}</div>)}
        </Panel>
      )}

      {plan && analysis && (
        <div className="grid gap-5 lg:grid-cols-2 items-start">
          <div className="grid gap-5">
            <Panel>
              <H>Tu resumen</H>
              <div className="grid grid-cols-2 gap-3 mb-3">
                <div style={{ background: C.mist }} className="rounded-xl p-3"><Muted className="text-xs">Invertido</Muted><div className="font-bold tabular-nums">{money(analysis.invested)}</div></div>
                <div style={{ background: C.mist }} className="rounded-xl p-3"><Muted className="text-xs">Vuelto sin invertir</Muted><div className="font-bold tabular-nums">{money(analysis.change)}</div></div>
              </div>
              <div className="text-sm font-semibold mb-1">Compras propuestas</div>
              {plan.props.map((x, i) => {
                const o = x.p?.orders?.[0];
                return (
                  <div key={i} style={{ borderBottom: `1px solid ${C.line}` }} className="py-2 flex justify-between gap-2 text-sm">
                    <span><b>{x.row.symbol}</b> <Muted>· {x.row.pct}%</Muted></span>
                    {x.p?.can_execute && o.status === 'ok' ? <span className="tabular-nums">{num(o.quantity, 0)} u. × {hidden ? '••••' : num(o.limit_price)} = <b>{money(o.amount_ars)}</b></span> : <span style={{ color: C.neg }}>{x.error || o?.reason}</span>}
                  </div>
                );
              })}
            </Panel>
            <Panel style={{ border: `2px solid ${sem[1]}` }}>
              <div className="flex items-center justify-between gap-2 flex-wrap">
                <div className="flex items-center gap-2 font-bold text-lg"><ShieldAlert size={20} color={sem[1]} />El Abogado del Diablo</div>
                <span style={{ background: sem[2], color: sem[1] }} className="px-3 py-1 rounded-full text-sm font-bold">● {sem[0]}</span>
              </div>
              <div style={{ background: C.mist }} className="rounded-xl p-4 mt-3">
                <div style={{ color: C.accent }} className="text-xs font-bold uppercase tracking-wide">Pregunta de control</div>
                <p className="font-semibold mt-1 leading-relaxed">{analysis.question}</p>
              </div>
              <div className="mt-3 space-y-2">
                {analysis.warnings.map((w, i) => (
                  <div key={i} className="text-sm flex gap-2">
                    <span style={{ color: [C.muted, C.warn, C.neg][w.level] }} className="mt-0.5">{w.level ? <AlertTriangle size={15} /> : <CheckCircle2 size={15} />}</span>
                    <div><b>{w.title}.</b> <Muted>{w.text}</Muted></div>
                  </div>
                ))}
              </div>
              <div className="mt-4">
                <div className="text-sm font-semibold mb-2">Cómo quedaría tu cartera</div>
                {analysis.ranked.slice(0, 8).map((r) => (
                  <div key={r.s} className="mb-1.5">
                    <div className="flex justify-between text-xs"><span className="font-semibold">{r.s}</span><span style={{ color: r.w > CONC_LIMIT ? C.neg : C.muted }}>{num(r.w, 1)}%</span></div>
                    <div style={{ background: C.tab }} className="h-2 rounded-full overflow-hidden"><div style={{ width: `${Math.min(100, r.w)}%`, background: r.w > CONC_LIMIT ? C.neg : C.accent }} className="h-full rounded-full" /></div>
                  </div>
                ))}
              </div>
            </Panel>
          </div>
          <div className="grid gap-4">
            <Panel className="!p-4">
              <div className="font-bold">Análisis de cada orden</div>
              <Muted className="text-xs">El mismo análisis de la orden manual, para cada compra del aporte.</Muted>
              <div className="flex flex-wrap gap-2 mt-3">
                {plan.props.map((x, i) => x.p && (
                  <button key={i} onClick={() => setOpenIdx(i)} style={openIdx === i ? { background: C.accent, color: '#fff' } : { background: C.mist, color: C.accent }} className="text-xs font-semibold px-3 py-1.5 rounded-full">{x.row.symbol}</button>
                ))}
              </div>
            </Panel>
            {plan.props[openIdx]?.p ? <OperationReview p={plan.props[openIdx].p} ov={ov} money={money} hidden={hidden} /> : <Panel><Muted className="text-sm">{plan.props[openIdx]?.error || 'Sin análisis para este activo.'}</Muted></Panel>}
            <Panel>
              <label className="flex items-start gap-3 cursor-pointer">
                <input type="checkbox" checked={ack} onChange={(e) => setAck(e.target.checked)} className="mt-1 w-5 h-5 accent-[#612BFF]" />
                <span className="text-sm leading-relaxed">Leí el análisis del Abogado del Diablo y autorizo enviar {analysis.ok.length} {analysis.ok.length === 1 ? 'orden' : 'órdenes'} por {money(analysis.invested)}.</span>
              </label>
              {analysis.short && <p style={{ color: C.neg }} className="text-sm mt-3 font-semibold">No alcanza el efectivo en T0 para todas las compras. Bajá el aporte o quitá algún activo.</p>}
              <div className="flex gap-3 mt-4">
                <Btn kind="ghost" onClick={() => setPlan(null)} className="flex-1">Editar</Btn>
                <Btn onClick={run} disabled={!ack || busy || left === 0 || !analysis.ok.length || analysis.short} className="flex-1">{busy ? 'Enviando…' : analysis.short ? 'Falta efectivo' : left === 0 ? 'Venció: calculá de nuevo' : `Concretar compra (${left}s)`}</Btn>
              </div>
            </Panel>
          </div>
        </div>
      )}

      {picker && <AssetPicker onPick={addAsset} onClose={() => setPicker(false)} exclude={rows.map((r) => r.symbol)} />}
    </div>
  );
}

// ============================================================================ MIS INVERSIONES
function PortfolioScreen({ ov, money, openTicket, goto, toast, refresh }) {
  const w = weightsOf(ov);
  const cancel = async (id) => { try { await API.cancelOrder(id); toast('ORDEN CANCELADA', `#${id}`); } catch (e) { toast('NO SE PUDO CANCELAR', e.message, 'neg'); } refresh(); };
  return (
    <div className="grid gap-5">
      <Panel>
        <H sub="Tus tenencias valuadas en pesos.">Mis inversiones</H>
        {!w.length ? (<><Empty icon={PieChart} title="Sin inversiones para mostrar" /><div className="text-center"><Btn onClick={() => goto('explore')}>Explorar inversiones</Btn></div></>) : w.map((p) => {
          const r = p.avg_price ? ((p.price - p.avg_price) / p.avg_price) * 100 : 0;
          return (
            <div key={p.symbol} style={{ borderBottom: `1px solid ${C.line}` }} className="py-3 flex items-center justify-between gap-3 flex-wrap">
              <div><div className="font-semibold">{p.symbol} <Muted className="text-xs font-normal">· {p.type}</Muted></div>
                <Muted className="text-xs">{num(p.quantity, 0)} nominales · Promedio {num(p.avg_price)} · <span style={{ color: r >= 0 ? C.pos : C.neg }}>Rendimiento {num(r)}%</span></Muted></div>
              <div className="flex items-center gap-3">
                <div className="text-right"><div className="font-semibold tabular-nums">{money(p.value_ars)}</div><Muted className="text-xs" >{num(p.weight, 1)}% de la cartera</Muted></div>
                <Btn kind="ghost" onClick={() => openTicket(p.symbol, 'sell')}>Vender</Btn>
              </div>
            </div>
          );
        })}
      </Panel>
      <Panel>
        <H>Órdenes abiertas</H>
        {(ov?.open_orders || []).length ? ov.open_orders.map((o) => (
          <div key={o.order_id} style={{ borderBottom: `1px solid ${C.line}` }} className="py-2 flex items-center justify-between gap-2 text-sm">
            <span>{o.side === 'buy' ? 'Compra' : 'Venta'} {num(o.quantity, 0)} <b>{o.symbol}</b> <Muted>· límite {num(o.limit_price)} · #{o.order_id}</Muted></span>
            <button onClick={() => cancel(o.order_id)} style={{ color: C.neg }} className="font-semibold">Cancelar</button>
          </div>
        )) : <Muted className="text-sm">No hay órdenes abiertas.</Muted>}
      </Panel>
      <Panel>
        <H>Actividad de la sesión</H>
        {(ov?.runs || []).length ? ov.runs.map((r) => (
          <div key={r.run_id} style={{ borderBottom: `1px solid ${C.line}` }} className="py-2 text-sm">
            <b>{r.play_title}</b> <Muted>· {(r.created_at || '').slice(11, 19)} · {r.status}</Muted>
            <div><Muted className="text-xs">{(r.orders || []).map((o) => `${o.side === 'buy' ? 'Compra' : 'Venta'} ${o.filled_quantity}/${o.quantity} ${o.symbol} a ${num(o.avg_price || o.limit_price)} · ${o.status}`).join(' | ')}</Muted></div>
          </div>
        )) : <Muted className="text-sm">Sin movimientos en esta sesión.</Muted>}
      </Panel>
    </div>
  );
}

// ============================================================================ MI DINERO
function WalletScreen({ ov, money }) {
  const committed = (ov?.open_orders || []).filter((o) => o.side === 'buy').reduce((a, o) => a + (o.quantity || 0) * (o.limit_price || 0), 0);
  const usdArs = (ov?.cash?.usd || 0) * (ov?.usd_valued_at_mep || 0);
  return (
    <div className="grid gap-5 md:grid-cols-2">
      <Panel className="md:col-span-2">
        <Muted className="text-sm">Tu disponible total</Muted>
        <div className="text-4xl font-bold tabular-nums mt-1">{money((ov?.cash?.t0 || 0) + (ov?.cash?.t1 || 0) + usdArs)}</div>
        <Muted className="text-xs">Pesos más dólares valuados a MEP {ov?.usd_valued_at_mep ? num(ov.usd_valued_at_mep) : '—'}.</Muted>
      </Panel>
      <Panel>
        <H sub="Cuándo vas a tener disponible cada peso.">Plazos de tu dinero</H>
        {[['Inmediato (T0)', ov?.cash?.t0], ['24 hs (T1)', ov?.cash?.t1]].map(([k, v]) => (
          <div key={k} style={{ borderBottom: `1px solid ${C.line}` }} className="py-2 flex justify-between text-sm"><Muted>{k}</Muted><b className="tabular-nums">{money(v || 0)}</b></div>
        ))}
        <div className="py-2 flex justify-between text-sm"><Muted>Dólares</Muted><b className="tabular-nums">{money(ov?.cash?.usd || 0, 'USD')}</b></div>
      </Panel>
      <Panel>
        <H sub="Por operaciones pendientes.">Dinero comprometido</H>
        <div className="text-2xl font-bold tabular-nums">{money(committed)}</div>
        <p style={{ background: C.mist }} className="text-sm rounded-xl p-3 mt-3 leading-relaxed">El disponible es el dinero que podés usar para invertir. El dinero comprometido corresponde a operaciones pendientes.</p>
      </Panel>
    </div>
  );
}

// ============================================================================ TICKET (comprar / vender)
function TicketModal({ initial, onClose, money, toast, refresh, ov, hidden }) {
  const [side, setSide] = useState(initial.side);
  const [symbol, setSymbol] = useState(initial.symbol);
  const [amount, setAmount] = useState(50000);
  const [limit, setLimit] = useState('');
  const [p, setP] = useState(null);
  const [ack, setAck] = useState(false);
  const [busy, setBusy] = useState(false);
  const o = p?.orders?.[0];
  const pos = ov?.positions?.find((x) => x.symbol === symbol);
  const go = async () => {
    setBusy(true);
    try { setP(await API.propose(symbol, side, Number(amount), { limit: limit || null })); setAck(false); } catch (e) { toast('NO SE PUDO VALIDAR', e.message, 'neg'); }
    setBusy(false);
  };
  const exec = async () => {
    setBusy(true);
    try { const r = await API.execute(p.proposal_id); const x = r.orders?.[0] || {}; toast('ORDEN ENVIADA', `#${x.order_id} · ${x.status}`, 'pos'); onClose(); refresh(); }
    catch (e) { toast('NO SE EJECUTÓ', e.message, 'neg'); setP(null); }
    setBusy(false);
  };
  return (
    <div className="fixed inset-0 z-40 bg-[#13084E]/60 backdrop-blur-sm flex items-end sm:items-center justify-center p-0 sm:p-4" role="dialog" aria-modal="true" aria-label={`Operar ${symbol}`}>
      <div style={{ background: C.paper }} className="w-full sm:max-w-lg rounded-t-3xl sm:rounded-3xl p-5 max-h-[90vh] overflow-y-auto">
        <div className="flex items-center justify-between mb-3"><h2 className="text-lg font-bold">{side === 'buy' ? 'Comprar' : 'Vender'} {symbol}</h2><button onClick={onClose} aria-label="Cerrar"><X /></button></div>
        <div style={{ background: C.tab }} className="grid grid-cols-2 p-1 rounded-full mb-4">
          {[['buy', 'Comprar'], ['sell', 'Vender']].map(([k, l]) => <button key={k} onClick={() => { setSide(k); setP(null); }} style={side === k ? { background: C.paper, color: C.accent } : { color: C.muted }} className="py-2 rounded-full font-semibold text-sm min-h-[40px]">{l}</button>)}
        </div>
        <label className="block text-sm font-medium mb-1">Activo</label>
        <input value={symbol} onChange={(e) => { setSymbol(e.target.value.toUpperCase()); setP(null); }} style={{ border: `1px solid ${C.line}` }} className="w-full px-4 py-2.5 rounded-xl font-semibold uppercase mb-3 outline-none" />
        <label className="block text-sm font-medium mb-1">Monto en pesos</label>
        <input type="number" min="1" value={amount} onChange={(e) => { setAmount(e.target.value); setP(null); }} style={{ border: `1px solid ${C.line}` }} className="w-full px-4 py-2.5 rounded-xl font-semibold tabular-nums outline-none" />
        <label className="block text-sm font-medium mb-1 mt-3">Precio límite (opcional)</label>
        <input type="number" min="0" step="0.01" value={limit} onChange={(e) => { setLimit(e.target.value); setP(null); }} placeholder="Vacío: se usa la punta del libro" style={{ border: `1px solid ${C.line}` }} className="w-full px-4 py-2.5 rounded-xl tabular-nums outline-none" />
        <Muted className="text-xs block mt-1">{side === 'buy' ? `Disponible T0: ${money(ov?.cash?.t0 || 0)}` : pos ? `Tenés ${num(pos.quantity, 0)} u. (${money(pos.value_ars)})` : 'No tenés este activo'}</Muted>
        {!p ? <Btn onClick={go} disabled={busy || !symbol || !(Number(amount) > 0)} className="w-full mt-4">{busy ? 'Validando…' : 'Revisar orden'}</Btn> : (
          <div className="mt-4">
            <OperationReview p={p} ov={ov} money={money} hidden={hidden} />
            {!p.can_execute || o.status !== 'ok' ? null : (
              <>
                <label className="flex items-start gap-3 mt-3 cursor-pointer text-sm"><input type="checkbox" checked={ack} onChange={(e) => setAck(e.target.checked)} className="mt-0.5 w-5 h-5 accent-[#612BFF]" />Revisé la orden y la confirmo.</label>
                <Btn onClick={exec} disabled={!ack || busy} className="w-full mt-3">{busy ? 'Enviando…' : 'Confirmar orden'}</Btn>
              </>
            )}
          </div>
        )}
      </div>
    </div>
  );
}

// ============================================================================ REVISIÓN COMPLETA DE UNA ORDEN (punto 3)
function OperationReview({ p, ov, money, hidden }) {
  const o = p.orders[0];
  const eq = ov?.equity_now_ars || 0;
  const t0 = ov?.cash?.t0 || 0;
  const amount = o.amount_ars || 0;
  const be = p.breakeven_pct || 1.2;
  const buy = o.side === 'buy';
  const cashUse = buy && t0 ? (amount / t0) * 100 : null;
  const pos = ov?.positions?.find((x) => x.symbol === o.symbol);
  const share = eq ? (((pos?.value_ars || 0) + (buy ? amount : -amount)) / eq) * 100 : null;
  const checks = p.checks || [];
  const blocked = !p.can_execute || o.status !== 'ok';
  const Card = ({ icon: I, title, sub, children }) => (
    <div style={{ border: `1px solid ${C.line}` }} className="rounded-2xl p-4">
      <div className="flex items-center gap-2 font-semibold"><I size={17} color={C.accent} />{title}</div>
      {sub && <Muted className="text-xs">{sub}</Muted>}
      <div className="mt-2 text-sm space-y-1.5">{children}</div>
    </div>
  );
  return (
    <div className="space-y-3">
      <Card icon={CheckCircle2} title="Antes de confirmar">
        <div className="flex justify-between"><Muted>Operación</Muted><b>{buy ? 'Compra' : 'Venta'} {num(o.quantity, 0)} {o.symbol}</b></div>
        <div className="flex justify-between"><Muted>Precio límite</Muted><span>{hidden ? '••••' : num(o.limit_price)} {o.currency === 'USD' ? 'USD' : ''}</span></div>
        <div className="flex justify-between"><Muted>Plazo</Muted><span>{o.settlement_term}</span></div>
        <div className="flex justify-between"><Muted>Importe</Muted><b>{money(amount)}</b></div>
        {blocked && <p style={{ color: C.neg }} className="font-semibold">No se puede ejecutar: {o.reason || 'no pasó los controles'}.</p>}
        {!blocked && o.reason && <Muted className="block text-xs">{o.reason}</Muted>}
        {checks.map((c, i) => <p key={i} style={{ color: c.level === 'red' ? C.neg : C.warn }}><AlertTriangle size={13} className="inline mr-1" /><b>{c.title}.</b> {c.detail}</p>)}
      </Card>
      <Card icon={Wallet} title="Cómo impacta en tu dinero" sub={`Tu ${buy ? 'compra' : 'venta'} en números. Todavía no se envió la orden.`}>
        {cashUse !== null && <p>Esta compra usaría aproximadamente <b>{num(cashUse, 1)}%</b> de tu dinero disponible en T0.</p>}
        {share !== null && <p>Después de {buy ? 'comprar' : 'vender'}, {o.symbol} representaría cerca de <b style={{ color: share > CONC_LIMIT ? C.neg : C.ink }}>{num(Math.max(0, share), 1)}%</b> del valor de tu cuenta.{share > CONC_LIMIT ? ' Es mucho para un solo activo.' : ''}</p>}
      </Card>
      {buy && (
        <Card icon={LineChart} title="Si el precio sube o baja" sub="Ejemplos para entender el riesgo, no una previsión.">
          {[-10, -5, 5, 10].map((pct) => {
            const r = amount * (pct / 100) - amount * (be / 100);
            return <div key={pct} className="flex justify-between"><Muted>Si {pct > 0 ? 'sube' : 'baja'} {Math.abs(pct)}%</Muted><b style={{ color: r >= 0 ? C.pos : C.neg }}>{hidden ? '••••' : `${r >= 0 ? '+' : '−'}$ ${num(Math.abs(r))}`}</b></div>;
          })}
          <p className="text-xs pt-1"><Muted>Para recuperar los costos de comprar y vender, el precio tendría que subir aproximadamente <b>{num(be, 1)}%</b>. Si no cambia, igual hay costos.</Muted></p>
        </Card>
      )}
      <Card icon={AlertTriangle} title="Qué puede salir distinto">
        {typeof o.day_change_pct === 'number' && <p>El precio varió <b>{num(o.day_change_pct)}%</b> hoy. Ese movimiento no indica por sí solo si conviene operar.</p>}
        <p>Es una orden límite: si el mercado se aleja de tu precio, puede ejecutarse en parte o no ejecutarse.</p>
      </Card>
      <Card icon={ShieldCheck} title="Cómo se intenta cuidar tu operación">
        <p>Precio límite tomado del libro, sin perseguir el precio. Cada propuesta es de un solo uso y vence a los 60 s, y cada orden lleva una clave para no duplicarse si hay reintentos.</p>
      </Card>
    </div>
  );
}

// ============================================================================ COPILOTO · pestañas
function CopilotTabs(props) {
  const { ov, health, demo } = props;
  const [mode, setMode] = useState('aporte');
  const ordersOn = health?.orders_enabled;
  return (
    <div className="grid gap-5">
      <Panel className="!py-3">
        <div className="flex items-center justify-between gap-2 flex-wrap">
          <span className="flex items-center gap-2 text-xs font-semibold tracking-widest uppercase" style={{ color: C.muted }}>
            <CheckCircle2 size={18} color={ov ? C.pos : C.inactive} />{ov ? (demo ? 'Cuenta de demo' : 'Cuenta conectada') : 'Conectando…'}
          </span>
          <span style={{ background: ordersOn ? C.posBg : C.warnBg, color: ordersOn ? C.pos : C.warn }} className="text-xs font-bold tracking-wider px-3 py-1 rounded-full">{ordersOn ? 'OPERACIONES' : 'SOLO LECTURA'}</span>
        </div>
      </Panel>
      <Panel>
        <div className="text-xs font-semibold tracking-widest uppercase" style={{ color: C.muted }}>Decisiones con control</div>
        <div className="text-2xl font-bold mt-1">Revisá antes de confirmar.</div>
        <Muted className="text-sm">Elegí una operación. Vos tenés la última palabra.</Muted>
        <div style={{ background: C.tab }} className="grid grid-cols-3 p-1 rounded-full mt-4" role="tablist">
          {[['aporte', 'Aporte mensual'], ['manual', 'Orden manual'], ['quieta', 'Plata quieta']].map(([k, l]) => (
            <button key={k} role="tab" aria-selected={mode === k} onClick={() => setMode(k)} style={mode === k ? { background: C.paper, color: C.ink, boxShadow: '0 1px 3px rgba(0,0,0,.08)' } : { color: C.muted }} className="py-2.5 rounded-full text-sm font-semibold min-h-[44px]">{l}</button>
          ))}
        </div>
      </Panel>
      {mode === 'aporte' && <CopilotScreen {...props} />}
      {mode === 'manual' && <ManualOrder {...props} />}
      {mode === 'quieta' && <IdleCash {...props} />}
    </div>
  );
}

function ManualOrder({ ov, money, hidden, toast, refresh }) {
  const [symbol, setSymbol] = useState('GGAL');
  const [side, setSide] = useState('buy');
  const [by, setBy] = useState('amount');
  const [value, setValue] = useState(100000);
  const [limit, setLimit] = useState('');
  const [p, setP] = useState(null);
  const [ack, setAck] = useState(false);
  const [busy, setBusy] = useState(false);
  const [left, setLeft] = useState(0);
  useEffect(() => { if (!p) return undefined; const id = setInterval(() => setLeft((s) => Math.max(0, s - 1)), 1000); return () => clearInterval(id); }, [p]);
  const reset = () => { setP(null); setAck(false); };
  const review = async () => {
    setBusy(true);
    try {
      const r = await API.propose(symbol.trim(), side, by === 'amount' ? value : 0, { quantity: by === 'qty' ? value : null, limit: limit || null });
      setP(r); setLeft(r.expires_in_s || 60); setAck(false);
    } catch (e) { toast('NO SE PUDO REVISAR', e.message, 'neg'); }
    setBusy(false);
  };
  const exec = async () => {
    setBusy(true);
    try { const r = await API.execute(p.proposal_id); const o = r.orders?.[0] || {}; toast('ORDEN ENVIADA', `#${o.order_id} · ${o.symbol} · ${o.status}`, 'pos'); reset(); refresh(); }
    catch (e) { toast('NO SE EJECUTÓ', e.message, 'neg'); reset(); }
    setBusy(false);
  };
  const blocked = p && (!p.can_execute || p.orders[0].status !== 'ok');
  const inp = { border: `1px solid ${C.line}` };
  return (
    <div className="grid gap-5 lg:grid-cols-[1fr_1.1fr] items-start">
      <Panel>
        <H sub="La moneda, el precio y las cantidades finales se muestran en la revisión.">Orden manual</H>
        <div style={{ background: C.tab }} className="grid grid-cols-2 p-1 rounded-full mb-3">
          {[['buy', 'Comprar'], ['sell', 'Vender']].map(([k, l]) => <button key={k} onClick={() => { setSide(k); reset(); }} style={side === k ? { background: C.paper, color: k === 'buy' ? C.pos : C.neg } : { color: C.muted }} className="py-2 rounded-full font-semibold text-sm min-h-[40px]">{l}</button>)}
        </div>
        <label className="block text-sm font-medium mb-1">Símbolo</label>
        <input value={symbol} onChange={(e) => { setSymbol(e.target.value.toUpperCase()); reset(); }} style={inp} className="w-full px-4 py-2.5 rounded-xl font-semibold uppercase mb-3 outline-none" />
        <div className="flex items-center justify-between mb-1">
          <label className="text-sm font-medium">{by === 'amount' ? 'Monto' : 'Cantidad'}</label>
          <button onClick={() => { setBy(by === 'amount' ? 'qty' : 'amount'); setValue(by === 'amount' ? 10 : 100000); reset(); }} style={{ color: C.accent }} className="text-xs font-semibold">Usar {by === 'amount' ? 'cantidad' : 'monto'}</button>
        </div>
        <input type="number" min="1" value={value} onChange={(e) => { setValue(e.target.value); reset(); }} style={inp} className="w-full px-4 py-2.5 rounded-xl font-semibold tabular-nums mb-3 outline-none" />
        <label className="block text-sm font-medium mb-1">Precio límite (opcional)</label>
        <input type="number" min="0" step="0.01" value={limit} onChange={(e) => { setLimit(e.target.value); reset(); }} placeholder="Si lo dejás vacío, se usa la punta del libro" style={inp} className="w-full px-4 py-2.5 rounded-xl tabular-nums outline-none" />
        <Muted className="text-xs block mt-2">Disponible T0: {money(ov?.cash?.t0 || 0)}</Muted>
        <Btn onClick={review} disabled={busy || !symbol || !(Number(value) > 0)} className="w-full mt-4">{busy && !p ? 'Revisando…' : 'Revisar operación'}</Btn>
      </Panel>
      <div className="grid gap-4">
        {!p ? <Panel><Empty icon={ShieldCheck} title="Revisá qué estás por operar" text="Vas a ver cuánto dinero necesitás y qué riesgos asumís antes de confirmar." /></Panel> : (
          <>
            <OperationReview p={p} ov={ov} money={money} hidden={hidden} />
            {!blocked && (
              <Panel>
                <label className="flex items-start gap-3 cursor-pointer text-sm"><input type="checkbox" checked={ack} onChange={(e) => setAck(e.target.checked)} className="mt-0.5 w-5 h-5 accent-[#612BFF]" />Revisé la operación y la confirmo.</label>
                <div className="flex gap-3 mt-3">
                  <Btn kind="ghost" onClick={reset} className="flex-1">Editar</Btn>
                  <Btn onClick={exec} disabled={!ack || busy || left === 0} className="flex-1">{busy ? 'Enviando…' : left === 0 ? 'Venció: revisá de nuevo' : `Confirmar (${left}s)`}</Btn>
                </div>
              </Panel>
            )}
          </>
        )}
      </div>
    </div>
  );
}

// Plata quieta: cauciones con tasas de IOL y fondos (TNA de referencia), con propuesta y confirmación.
function IdleCash({ ov, money, toast, refresh }) {
  const [data, setData] = useState(null);
  const [err, setErr] = useState('');
  const [amount, setAmount] = useState('');
  const [pick, setPick] = useState(null);
  const [prop, setProp] = useState(null);
  const [ack, setAck] = useState(false);
  const [busy, setBusy] = useState(false);
  const [done, setDone] = useState(null);
  const load = useCallback(() => API.getIdle().then((d) => { setData(d); setErr(''); }).catch((e) => setErr(e.message)), []);
  useEffect(() => { load(); const id = setInterval(load, 30000); return () => clearInterval(id); }, [load]);
  const options = data?.options || [];
  const cash = data?.cash_t0 ?? ov?.cash?.t0 ?? 0;
  const amt = Number(amount);
  const reset = () => { setProp(null); setAck(false); setDone(null); };
  const [cmp, setCmp] = useState(null); // comparación de todas las opciones para sugerir
  const [comparing, setComparing] = useState(false);
  const compare = async () => {
    setComparing(true); setCmp(null);
    const rows = [];
    for (const o of options.filter((x) => x.tna)) {
      try {
        const p = await API.idlePropose(o.id, amt);
        const blocked = (p.checks || []).filter((c) => c.level === 'red');
        rows.push({ o, p, ok: !blocked.length, why: blocked.map((c) => c.detail).join(' '), month: (p.interest_net_ars / o.days) * 30 });
      } catch (e) { rows.push({ o, ok: false, why: e.message, month: 0 }); }
    }
    rows.sort((a, b) => (b.ok - a.ok) || (b.p?.tna_net || 0) - (a.p?.tna_net || 0));
    setCmp({ rows, amount: amt }); setComparing(false);
  };
  const ask = async () => {
    setBusy(true); reset();
    try { setProp(await API.idlePropose(pick, amt)); } catch (e) { toast('NO SE PUDO CALCULAR', e.message, 'neg'); }
    setBusy(false);
  };
  const send = async () => {
    setBusy(true);
    try {
      const r = await API.idleExecute(prop.proposal_id);
      setDone(r); toast(r.kind === 'caucion' ? 'CAUCIÓN ENVIADA' : 'SUSCRIPCIÓN ENVIADA', `${r.option} · #${r.reference}`);
      load(); refresh?.();
    } catch (e) { toast('NO SE PUDO ENVIAR', e.message, 'neg'); }
    setBusy(false);
  };
  const badge = (o) => (o.source === 'iol' ? 'Tasa IOL' : o.source === 'referencia' ? 'Referencia' : o.source === 'demo' ? 'Demo' : 'Sin tasa');
  return (
    <div className="grid gap-5 lg:grid-cols-[1fr_1.1fr] items-start">
      <Panel>
        <label className="block font-semibold mb-2" htmlFor="idle-amount">Efectivo a poner a rendir (ARS)</label>
        <input id="idle-amount" type="number" min="1" value={amount} onChange={(e) => { setAmount(e.target.value); reset(); }} placeholder="Efectivo a poner a rendir (ARS)" style={{ border: `1px solid ${C.line}` }} className="w-full px-4 py-3 rounded-xl text-lg tabular-nums outline-none" />
        <div className="flex items-center justify-between mt-3">
          <Muted className="text-sm">Disponible T0 · {money(cash)}</Muted>
          {cash > 0 && <button onClick={() => { setAmount(String(Math.floor(cash))); reset(); }} style={{ color: C.accent }} className="text-sm font-semibold">Usar todo</button>}
        </div>
        {err && <Muted className="text-sm block mt-3">{err}</Muted>}
        {data?.notes?.map((n) => <Muted key={n} className="text-xs block mt-2">{n}</Muted>)}
        {!data && !err ? <Muted className="text-sm block mt-3">Buscando tasas en IOL…</Muted> : !options.length ? (
          <Muted className="text-sm block mt-3">Sin opciones disponibles</Muted>
        ) : (
          <div className="mt-3 space-y-2">
            {options.map((o) => (
              <label key={o.id} style={{ border: `1px solid ${pick === o.id ? C.accent : C.line}`, background: pick === o.id ? C.mist : C.paper, opacity: o.tna ? 1 : 0.6 }} className="flex items-center gap-3 p-3 rounded-xl cursor-pointer">
                <input type="radio" name="idle" disabled={!o.tna} checked={pick === o.id} onChange={() => { setPick(o.id); reset(); }} className="accent-[#612BFF] w-4 h-4" />
                <div className="flex-1">
                  <div className="text-sm font-semibold flex items-center gap-2">{o.name}<span style={{ background: C.tab, color: C.muted }} className="text-[10px] font-bold px-2 py-0.5 rounded-full uppercase">{badge(o)}</span></div>
                  <Muted className="text-xs">{o.tna ? `TNA ${num(o.tna, 1)}%` : 'Sin tasa ahora'} · {o.days} {o.days === 1 ? 'día' : 'días'} · mínimo {money(o.min || 0)}</Muted>
                </div>
              </label>
            ))}
          </div>
        )}
        <div className="grid grid-cols-2 gap-2 mt-4">
          <Btn kind="ghost" onClick={compare} disabled={comparing || !(amt > 0) || !options.some((o) => o.tna)}>{comparing ? 'Comparando…' : '¿Qué me conviene?'}</Btn>
          <Btn onClick={ask} disabled={busy || !pick || !(amt > 0)}>{busy && !prop ? 'Calculando…' : 'Calcular rendimiento'}</Btn>
        </div>
        {data?.updated_at && <Muted className="text-xs block mt-2">Tasas actualizadas {data.updated_at}</Muted>}
      </Panel>
      <div className="grid gap-5">
      {cmp && <IdleSuggestion cmp={cmp} money={money} onUse={(r) => { setPick(r.o.id); setProp(r.p); setAck(false); setDone(null); }} />}
      <Panel>
        {!prop ? <Empty icon={CalendarClock} title="Simulá cuánto rinde tu plata quieta" text="Elegí un monto y un destino. Las cauciones usan la tasa del libro de IOL; los fondos, una TNA de referencia." /> : (
          <>
            <H sub={prop.option.note}>{prop.option.name}</H>
            <div className="grid grid-cols-2 gap-3">
              <div style={{ background: C.mist }} className="rounded-xl p-3"><Muted className="text-xs">Interés en {prop.option.days} {prop.option.days === 1 ? 'día' : 'días'}</Muted><div className="font-bold tabular-nums">{money(prop.interest_gross_ars)}</div></div>
              <div style={{ background: C.mist }} className="rounded-xl p-3"><Muted className="text-xs">Comisión estimada</Muted><div className="font-bold tabular-nums">{money(prop.fees_ars)}</div></div>
              <div style={{ background: C.mist }} className="rounded-xl p-3"><Muted className="text-xs">Neto</Muted><div className="font-bold tabular-nums" style={{ color: prop.interest_net_ars >= 0 ? C.pos : C.neg }}>{money(prop.interest_net_ars)}</div></div>
              <div style={{ background: C.mist }} className="rounded-xl p-3"><Muted className="text-xs">TNA neta · 30 días renovando</Muted><div className="font-bold tabular-nums">{num(prop.tna_net, 1)}% · {money(prop.month_gross_ars)}</div></div>
            </div>
            {prop.checks?.map((c) => (
              <p key={c.title} style={{ color: c.level === 'red' ? C.neg : C.warn }} className="text-sm mt-3"><b>{c.title}:</b> {c.detail}</p>
            ))}
            {done ? (
              <p style={{ color: C.pos }} className="text-sm font-semibold mt-4">Enviado a IOL · #{done.reference} · {done.sent_at}</p>
            ) : prop.can_execute && (
              <>
                <label className="flex items-start gap-2 text-sm mt-4 cursor-pointer">
                  <input type="checkbox" checked={ack} onChange={(e) => setAck(e.target.checked)} className="accent-[#612BFF] w-4 h-4 mt-0.5" />
                  <span>Entiendo que {prop.option.kind === 'caucion' ? `la plata queda colocada ${prop.option.days} ${prop.option.days === 1 ? 'día' : 'días'}` : 'suscribo cuotapartes del fondo'} y que la tasa no está garantizada.</span>
                </label>
                <Btn onClick={send} disabled={!ack || busy} className="w-full mt-3">{busy ? 'Enviando…' : `Colocar ${money(prop.amount)}`}</Btn>
              </>
            )}
            <Muted className="text-xs block mt-3">Estimación antes de impuestos. La propuesta vence en {prop.expires_in_s} s.</Muted>
          </>
        )}
      </Panel>
      </div>
    </div>
  );
}

// Sugerencia de Plata quieta: ordena las opciones por rendimiento neto anual (TNA neta de comisiones)
// con las propuestas que calcula el backend, y explica por qué conviene la primera.
function IdleSuggestion({ cmp, money, onUse }) {
  const ok = cmp.rows.filter((r) => r.ok);
  const best = ok[0];
  const second = ok[1];
  const fastest = [...ok].sort((a, b) => a.o.days - b.o.days)[0];
  const diff = best && second ? best.month - second.month : 0;
  return (
    <Panel style={{ border: `2px solid ${best ? C.pos : C.line}` }}>
      <div className="flex items-center gap-2 font-bold text-lg"><Sparkles size={20} color={C.accent} />Sugerencia para {money(cmp.amount)}</div>
      {!best ? <p className="text-sm mt-2" style={{ color: C.neg }}>Ninguna opción está disponible para este monto. Revisá el mínimo o tu saldo.</p> : (
        <>
          <div style={{ background: C.posBg }} className="rounded-xl p-4 mt-3">
            <div style={{ color: C.pos }} className="text-xs font-bold uppercase tracking-wide">Te conviene</div>
            <div className="font-bold text-lg">{best.o.name}</div>
            <p className="text-sm mt-1">Rinde <b>{num(best.p.tna_net, 1)}% anual neto</b> de comisiones: unos <b>{money(best.month)}</b> por mes renovando.
              {second && diff > 0 && <> Son <b>{money(diff)}</b> más por mes que {second.o.name}.</>}</p>
            {fastest && fastest.o.id !== best.o.id && <p className="text-xs mt-2"><Muted>Si puede que necesites la plata antes, {fastest.o.name} la libera en {fastest.o.days} {fastest.o.days === 1 ? 'día' : 'días'}.</Muted></p>}
            <Btn onClick={() => onUse(best)} className="mt-3">Usar esta opción</Btn>
          </div>
          <div className="overflow-x-auto mt-3">
            <table className="w-full text-sm min-w-[460px]">
              <thead><tr style={{ color: C.muted, borderBottom: `1px solid ${C.line}` }} className="text-xs text-left">
                <th className="py-2 font-medium">Opción</th><th className="py-2 font-medium text-right">TNA</th><th className="py-2 font-medium text-right">TNA neta</th><th className="py-2 font-medium text-right">Neto por mes</th><th className="py-2 font-medium text-right">Plazo</th>
              </tr></thead>
              <tbody>
                {cmp.rows.map((r) => (
                  <tr key={r.o.id} style={{ borderBottom: `1px solid ${C.line}`, opacity: r.ok ? 1 : 0.55 }}>
                    <td className="py-2"><button onClick={() => r.ok && onUse(r)} disabled={!r.ok} className="text-left font-medium">{r.o.name}{r === best && <span style={{ background: C.posBg, color: C.pos }} className="ml-2 text-[10px] font-bold px-2 py-0.5 rounded-full">MEJOR</span>}</button>
                      {!r.ok && <div style={{ color: C.neg }} className="text-xs">{r.why}</div>}</td>
                    <td className="py-2 pl-3 text-right tabular-nums whitespace-nowrap">{num(r.o.tna, 1)}%</td>
                    <td className="py-2 pl-3 text-right tabular-nums font-semibold whitespace-nowrap">{r.p ? `${num(r.p.tna_net, 1)}%` : '—'}</td>
                    <td className="py-2 pl-3 text-right tabular-nums whitespace-nowrap">{r.ok ? money(r.month) : '—'}</td>
                    <td className="py-2 pl-3 text-right whitespace-nowrap">{r.o.days} {r.o.days === 1 ? 'día' : 'días'}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <Muted className="text-xs block mt-2">La TNA neta descuenta las comisiones estimadas por IOL para este monto. Son estimaciones antes de impuestos; las tasas no están garantizadas.</Muted>
        </>
      )}
    </Panel>
  );
}

// ============================================================================ MERCADO (punto 1) y RADAR (punto 2)
function useLoad(fn, ms = 15000) {
  const [d, setD] = useState(null); const [e, setE] = useState('');
  useEffect(() => {
    let on = true;
    const go = () => fn().then((r) => on && (setD(r), setE(''))).catch((x) => on && setE(x.message));
    go(); const id = setInterval(go, ms); return () => { on = false; clearInterval(id); };
  }, [fn, ms]);
  return [d, e];
}

function MarketMovers({ openTicket }) {
  const [d, e] = useLoad(API.getMovers);
  const [q, setQ] = useState('');
  const Item = ({ r }) => (
    <button onClick={() => openTicket(r.symbol, 'buy')} style={{ borderBottom: `1px solid ${C.line}` }} className="w-full flex items-center justify-between py-2.5 text-left">
      <div><div className="font-semibold text-sm">{r.symbol}</div><Muted className="text-xs">{r.kind}{!r.live ? ' · cotización anterior' : ''}</Muted></div>
      <div className="text-right"><div className="text-sm tabular-nums">{num(r.last)}</div><div style={{ color: r.day_change_pct >= 0 ? C.pos : C.neg }} className="text-xs font-semibold">{r.day_change_pct >= 0 ? '+' : ''}{num(r.day_change_pct)}%</div></div>
    </button>
  );
  const rows = (d?.rows || []).filter((r) => r.symbol.includes(q.toUpperCase()));
  return (
    <Panel>
      <H sub={d ? `Actualizado ${d.updated_at}. Tocá un activo para operarlo.` : 'Cargando cotizaciones…'}>Mercado hoy</H>
      {e && <Muted className="text-sm">{e}</Muted>}
      {d && (
        <>
          <div className="grid sm:grid-cols-2 gap-4 mb-3">
            <div><div className="text-sm font-semibold mb-1" style={{ color: C.neg }}>Bajaron más</div>{d.losers?.length ? d.losers.map((r) => <Item key={r.symbol} r={r} />) : <Muted className="text-sm">Sin movimientos todavía.</Muted>}</div>
            <div><div className="text-sm font-semibold mb-1" style={{ color: C.pos }}>Subieron más</div>{d.gainers?.length ? d.gainers.map((r) => <Item key={r.symbol} r={r} />) : <Muted className="text-sm">Sin movimientos todavía.</Muted>}</div>
          </div>
          <details>
            <summary style={{ color: C.accent }} className="text-sm font-semibold cursor-pointer">Ver todas las cotizaciones ({d.rows?.length || 0})</summary>
            <input value={q} onChange={(ev) => setQ(ev.target.value)} placeholder="Filtrar símbolo" aria-label="Filtrar símbolo" style={{ background: C.tab }} className="w-full px-4 py-2 rounded-full text-sm outline-none my-2" />
            {rows.length ? rows.map((r) => <Item key={r.symbol} r={r} />) : <Muted className="text-sm">Sin activos para esta búsqueda</Muted>}
          </details>
        </>
      )}
    </Panel>
  );
}

function RadarModal({ onClose, money }) {
  const [d, e] = useLoad(API.getRadar, 20000);
  const best = d?.opportunities?.[0];
  return (
    <div className="fixed inset-0 z-40 bg-[#13084E]/60 backdrop-blur-sm flex items-end sm:items-center justify-center p-0 sm:p-4" role="dialog" aria-modal="true" aria-label="Radar de dólar">
      <div style={{ background: C.paper }} className="w-full sm:max-w-lg rounded-t-3xl sm:rounded-3xl p-5 max-h-[90vh] overflow-y-auto">
        <div className="flex items-center justify-between mb-1"><h2 className="text-lg font-bold">Radar de dólar</h2><button onClick={onClose} aria-label="Cerrar"><X /></button></div>
        <Muted className="text-sm">Cada bono o CEDEAR es una puerta para comprar o vender dólares, a su propio precio.</Muted>
        {e && <p style={{ color: C.neg }} className="text-sm mt-3">{e}</p>}
        {!d && !e && <Muted className="text-sm block mt-3">Escaneando puertas…</Muted>}
        {d && (
          <>
            <div style={{ background: C.mist }} className="rounded-xl p-3 mt-3 text-sm">
              <div className="flex justify-between"><Muted>MEP de referencia</Muted><b>{d.mep_ref ? money(d.mep_ref) : '—'}</b></div>
              <div className="flex justify-between"><Muted>Comisión por lado</Muted><span>{num(d.fee_per_side_pct)}%</span></div>
            </div>
            {best && (
              <div style={{ border: `1px solid ${best.profitable ? C.pos : C.line}` }} className="rounded-xl p-3 mt-3 text-sm">
                <div className="font-semibold">Mejor rulo: comprar vía {best.buy_via} · vender vía {best.sell_via}</div>
                <div>Bruto {num(best.gross_pct)}% · <b style={{ color: best.profitable ? C.pos : C.neg }}>Neto estimado {num(best.net_pct)}%</b></div>
                {!best.profitable && <Muted className="text-xs">Hoy no hay rulo rentable: las comisiones superan la diferencia.</Muted>}
              </div>
            )}
            <div className="mt-3">
              {(d.rows || []).filter((r) => r.status === 'ok').map((r) => (
                <div key={r.id} style={{ borderBottom: `1px solid ${C.line}` }} className="py-2 text-sm flex justify-between gap-2">
                  <div><b>{r.id}</b> <Muted className="text-xs">· {r.kind}</Muted>
                    {r.id === d.cheapest_buy?.id && <div style={{ color: C.pos }} className="text-xs">La más barata para comprar</div>}
                    {r.id === d.best_sell?.id && <div style={{ color: C.pos }} className="text-xs">La que más paga al vender</div>}</div>
                  <div className="text-right tabular-nums text-xs"><div>Comprás a {num(r.buy_usd)}</div><div>Vendés a {num(r.sell_usd)}</div></div>
                </div>
              ))}
              {!(d.rows || []).some((r) => r.status === 'ok') && <Muted className="text-sm">Sin puertas disponibles</Muted>}
            </div>
            {(d.notes || []).map((n, i) => <Muted key={i} className="text-xs block mt-2">{n}</Muted>)}
          </>
        )}
      </div>
    </div>
  );
}
