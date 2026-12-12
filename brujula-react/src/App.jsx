import React, { useCallback, useEffect, useMemo, useState } from 'react';
import {
  Home, Activity, PieChart, Wallet, Compass, Eye, EyeOff, Search, ShieldAlert, ShieldCheck, CheckCircle2,
  AlertTriangle, X, Plus, Trash2, Sparkles, ChevronRight, RefreshCw, Star, Landmark, Globe2, BarChart3, FileText,
  Layers, CalendarClock, DollarSign, Briefcase, LineChart,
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
  const ctx = { ov, health, demo, money, hidden, history, toast, refresh, openTicket: (symbol, side = 'buy') => setTicket({ symbol, side }), goto: setTab };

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
          {tab === 'copilot' && <CopilotScreen {...ctx} />}
          {tab === 'portfolio' && <PortfolioScreen {...ctx} />}
          {tab === 'wallet' && <WalletScreen {...ctx} />}
        </main>
      )}

      {ticket && <TicketModal {...ctx} initial={ticket} onClose={() => setTicket(null)} />}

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
function HomeScreen({ ov, money, history, goto, hidden }) {
  const [cur, setCur] = useState('ARS');
  const mep = ov?.usd_valued_at_mep || 0;
  const total = cur === 'ARS' ? ov?.equity_now_ars : mep ? (ov?.equity_now_ars || 0) / mep : 0;
  const vals = history.map((h) => h.v);
  return (
    <div className="grid gap-5 md:grid-cols-2">
      <button onClick={() => goto('explore')} style={{ background: C.tab, color: C.muted }} className="md:col-span-2 flex items-center gap-2 px-4 py-3 rounded-full text-sm text-left"><Search size={16} />Buscar por nombre o símbolo</button>
      <Panel className="md:col-span-2">
        <div className="flex items-center justify-between flex-wrap gap-2">
          <span className="font-semibold">Total</span>
          <label className="text-sm"><Muted>Expresado en </Muted>
            <select value={cur} onChange={(e) => setCur(e.target.value)} style={{ color: C.accent }} className="font-semibold bg-transparent">
              <option value="ARS">Pesos</option><option value="USD">Dólares</option>
            </select></label>
        </div>
        <div className="text-4xl font-bold mt-2 tabular-nums">{ov ? money(total, cur) : '—'}</div>
        <div className="text-sm mt-1"><Muted>Rend. de la sesión = </Muted>
          <b style={{ color: (ov?.pnl_ars || 0) >= 0 ? C.pos : C.neg }}>{money(ov?.pnl_ars || 0)} ({num(ov?.pnl_pct || 0)}%)</b></div>
        <div style={{ borderTop: `1px solid ${C.line}` }} className="mt-4 pt-4 flex items-center justify-between flex-wrap gap-3">
          <div><Muted className="text-sm">Disponible para invertir</Muted><div className="text-xl font-semibold tabular-nums">{money(ov?.cash?.t0 || 0)}</div></div>
          <Btn onClick={() => goto('copilot')}><span className="inline-flex items-center gap-2"><Compass size={16} />Invertir con el Copiloto</span></Btn>
        </div>
      </Panel>
      <Panel>
        <H sub="Patrimonio muestreado cada 5 segundos durante esta sesión.">Evolución de mi cuenta</H>
        <Spark values={vals} hidden={hidden} money={money} />
      </Panel>
      <Panel style={{ background: C.mist }}>
        <div className="flex items-center gap-2 font-bold" style={{ color: C.accent }}><ShieldCheck size={18} />Tu copiloto de inversión</div>
        <p className="text-sm mt-2 leading-relaxed">Decí cuánto querés invertir y cómo repartirlo. El copiloto arma las órdenes, te muestra los riesgos y <b>no envía nada sin tu confirmación</b>.</p>
        <button onClick={() => goto('copilot')} style={{ color: C.accent }} className="mt-3 text-sm font-semibold inline-flex items-center gap-1">Empezar mi aporte<ChevronRight size={16} /></button>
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

function ExploreScreen({ ov, openTicket }) {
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

// ============================================================================ COPILOTO (el producto)
function CopilotScreen({ ov, money, toast, refresh, hidden }) {
  const [amount, setAmount] = useState(100000);
  const [rows, setRows] = useState([{ symbol: 'SPY', pct: 60 }, { symbol: 'YPFD', pct: 40 }]);
  const [plan, setPlan] = useState(null); // {props:[{row, proposal|error}], at}
  const [busy, setBusy] = useState(false);
  const [ack, setAck] = useState(false);
  const [left, setLeft] = useState(0);
  const [results, setResults] = useState(null);
  const sum = rows.reduce((a, r) => a + Number(r.pct || 0), 0);
  const valid = sum === 100 && rows.every((r) => r.symbol.trim()) && Number(amount) > 0;

  useEffect(() => {
    if (!plan) return undefined;
    const id = setInterval(() => setLeft((s) => Math.max(0, s - 1)), 1000);
    return () => clearInterval(id);
  }, [plan]);

  const edit = (i, k, v) => { setRows(rows.map((r, j) => (j === i ? { ...r, [k]: k === 'symbol' ? v.toUpperCase() : v } : r))); setPlan(null); setResults(null); };
  const equalize = () => { const n = rows.length; const base = Math.floor(100 / n); setRows(rows.map((r, i) => ({ ...r, pct: base + (i < 100 - base * n ? 1 : 0) }))); setPlan(null); };

  const review = async () => {
    setBusy(true); setResults(null); setAck(false);
    const out = [];
    for (const r of rows) {
      const amt = Math.floor((Number(amount) * Number(r.pct)) / 100);
      try { out.push({ row: r, amt, p: await API.propose(r.symbol.trim(), 'buy', amt) }); }
      catch (e) { out.push({ row: r, amt, error: e.message }); }
    }
    setPlan({ props: out }); setLeft(60); setBusy(false);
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
    toast('APORTE ENVIADO', `${res.filter((r) => r.ok).length} de ${res.length} órdenes ejecutadas.`, res.every((r) => r.ok) ? 'pos' : 'warn');
  };

  // ---------------- Abogado del Diablo: análisis determinista con los datos de la cuenta
  const analysis = useMemo(() => {
    if (!plan || !ov) return null;
    const eq = ov.equity_now_ars || 0;
    const ok = plan.props.filter((x) => x.p?.can_execute);
    const invested = ok.reduce((a, x) => a + (x.p.orders[0].amount_ars || 0), 0);
    const change = Number(amount) - invested;
    const fees = invested * 0.006;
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
    plan.props.filter((x) => !x.p?.can_execute).forEach((x) => warnings.push({ level: 2, title: `${x.row.symbol} no se puede comprar`, text: x.error || x.p?.orders?.[0]?.reason || 'No pasó los controles.' }));
    warnings.push({ level: 0, title: 'Costo de operar', text: `Comisiones estimadas ${money(fees)}. Cada activo tiene que subir cerca de ${num(ok[0]?.p.breakeven_pct || 1.2, 1)}% para empatar.` });
    const level = warnings.some((w) => w.level === 2) ? 2 : warnings.some((w) => w.level === 1) ? 1 : 0;
    const drop = top ? top.v * 0.15 : 0;
    const question = top
      ? `Si ${top.s} cae 15% en un mes, tu cartera perdería ${hidden ? '••••' : money(drop)} solo por esa posición. ¿Seguís con este plan o lo repartís distinto?`
      : '¿Estás de acuerdo con este reparto?';
    return { ok, invested, change, fees, ranked, warnings, level, question };
  }, [plan, ov, amount, money, hidden]);

  const sem = analysis ? [['Adelante', C.pos, C.posBg], ['Revisar', C.warn, C.warnBg], ['Frená', C.neg, C.negBg]][analysis.level] : null;

  return (
    <div className="grid gap-5 lg:grid-cols-[1fr_1.1fr] items-start">
      <Panel>
        <H sub="Elegí cuánto invertir y cómo repartirlo. El copiloto calcula unidades enteras al precio de la punta vendedora.">Aporte mensual</H>
        <label className="block text-sm font-medium mb-1">Monto a invertir</label>
        <input type="number" min="1" step="1000" value={amount} onChange={(e) => { setAmount(e.target.value); setPlan(null); }} style={{ border: `1px solid ${C.line}` }} className="w-full px-4 py-3 rounded-xl text-lg font-semibold tabular-nums outline-none focus:border-[#612BFF]" />
        <Muted className="text-xs block mt-1">Disponible T0: {money(ov?.cash?.t0 || 0)}</Muted>
        <div className="flex flex-wrap gap-2 mt-3">
          {[['60/40 SPY · YPFD', [['SPY', 60], ['YPFD', 40]]], ['Tecno', [['AAPL', 34], ['NVDA', 33], ['MSFT', 33]]], ['Argentina', [['GGAL', 50], ['PAMP', 50]]]].map(([n, r]) => (
            <button key={n} onClick={() => { setRows(r.map(([symbol, pct]) => ({ symbol, pct }))); setPlan(null); }} style={{ background: C.mist, color: C.accent }} className="text-xs font-semibold px-3 py-1.5 rounded-full inline-flex items-center gap-1"><Sparkles size={12} />{n}</button>
          ))}
        </div>
        <div className="mt-4 space-y-2">
          {rows.map((r, i) => (
            <div key={i} className="flex items-center gap-2">
              <input value={r.symbol} onChange={(e) => edit(i, 'symbol', e.target.value)} aria-label={`Activo ${i + 1}`} style={{ border: `1px solid ${C.line}` }} className="w-28 px-3 py-2.5 rounded-xl font-semibold uppercase outline-none" />
              <input type="range" min="0" max="100" value={r.pct} onChange={(e) => edit(i, 'pct', Number(e.target.value))} aria-label={`Porcentaje de ${r.symbol}`} className="flex-1 accent-[#612BFF]" />
              <input type="number" min="0" max="100" value={r.pct} onChange={(e) => edit(i, 'pct', Number(e.target.value))} aria-label={`Porcentaje de ${r.symbol} en número`} style={{ border: `1px solid ${C.line}` }} className="w-16 px-2 py-2.5 rounded-xl text-right tabular-nums outline-none" />
              <span className="text-sm">%</span>
              <button onClick={() => { setRows(rows.filter((_, j) => j !== i)); setPlan(null); }} disabled={rows.length === 1} aria-label={`Quitar ${r.symbol}`} className="p-2"><Trash2 size={16} color={rows.length === 1 ? C.line : C.muted} /></button>
            </div>
          ))}
        </div>
        <div className="flex items-center justify-between mt-3 flex-wrap gap-2">
          <div className="flex gap-3">
            <button onClick={() => setRows([...rows, { symbol: '', pct: 0 }])} disabled={rows.length >= 8} style={{ color: C.accent }} className="text-sm font-semibold inline-flex items-center gap-1"><Plus size={16} />Agregar activo</button>
            <button onClick={equalize} style={{ color: C.accent }} className="text-sm font-semibold">Repartir igual</button>
          </div>
          <span style={{ color: sum === 100 ? C.pos : C.neg }} className="text-sm font-semibold">Total asignado {sum}%</span>
        </div>
        <Btn onClick={review} disabled={!valid || busy} className="w-full mt-5">{busy && !plan ? 'Calculando…' : 'Revisar plan'}</Btn>
      </Panel>

      <div className="grid gap-5">
        {!plan && !results && <Panel><Empty icon={Compass} title="Todavía no hay un plan" text="Completá el aporte y tocá Revisar plan. Nada se envía sin tu confirmación." /></Panel>}

        {results && (
          <Panel>
            <H>Resultado del aporte</H>
            {results.map((r, i) => <div key={i} className="text-sm flex items-center gap-2 py-1" style={{ color: r.ok ? C.pos : C.neg }}>{r.ok ? <CheckCircle2 size={16} /> : <AlertTriangle size={16} />}{r.text}</div>)}
          </Panel>
        )}

        {plan && analysis && (
          <>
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
                    {x.p?.can_execute ? <span className="tabular-nums">{num(o.quantity, 0)} u. × {hidden ? '••••' : num(o.limit_price)} = <b>{money(o.amount_ars)}</b></span>
                      : <span style={{ color: C.neg }}>{x.error || o?.reason}</span>}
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
                {analysis.ranked.slice(0, 6).map((r) => (
                  <div key={r.s} className="mb-1.5">
                    <div className="flex justify-between text-xs"><span className="font-semibold">{r.s}</span><span style={{ color: r.w > CONC_LIMIT ? C.neg : C.muted }}>{num(r.w, 1)}%</span></div>
                    <div style={{ background: C.tab }} className="h-2 rounded-full overflow-hidden"><div style={{ width: `${Math.min(100, r.w)}%`, background: r.w > CONC_LIMIT ? C.neg : C.accent }} className="h-full rounded-full" /></div>
                  </div>
                ))}
              </div>
            </Panel>

            <Panel>
              <label className="flex items-start gap-3 cursor-pointer">
                <input type="checkbox" checked={ack} onChange={(e) => setAck(e.target.checked)} className="mt-1 w-5 h-5 accent-[#612BFF]" />
                <span className="text-sm leading-relaxed">Leí el análisis del Abogado del Diablo y autorizo enviar {analysis.ok.length} {analysis.ok.length === 1 ? 'orden' : 'órdenes'} por {money(analysis.invested)}.</span>
              </label>
              <div className="flex gap-3 mt-4">
                <Btn kind="ghost" onClick={() => setPlan(null)} className="flex-1">Editar</Btn>
                <Btn onClick={run} disabled={!ack || busy || left === 0 || !analysis.ok.length} className="flex-1">{busy ? 'Enviando…' : left === 0 ? 'Venció: revisá de nuevo' : `Confirmar (${left}s)`}</Btn>
              </div>
            </Panel>
          </>
        )}
      </div>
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
function TicketModal({ initial, onClose, money, toast, refresh, ov }) {
  const [side, setSide] = useState(initial.side);
  const [symbol, setSymbol] = useState(initial.symbol);
  const [amount, setAmount] = useState(50000);
  const [p, setP] = useState(null);
  const [ack, setAck] = useState(false);
  const [busy, setBusy] = useState(false);
  const o = p?.orders?.[0];
  const pos = ov?.positions?.find((x) => x.symbol === symbol);
  const go = async () => {
    setBusy(true);
    try { setP(await API.propose(symbol, side, Number(amount))); setAck(false); } catch (e) { toast('NO SE PUDO VALIDAR', e.message, 'neg'); }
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
      <div style={{ background: C.paper }} className="w-full sm:max-w-md rounded-t-3xl sm:rounded-3xl p-5 max-h-[90vh] overflow-y-auto">
        <div className="flex items-center justify-between mb-3"><h2 className="text-lg font-bold">{side === 'buy' ? 'Comprar' : 'Vender'} {symbol}</h2><button onClick={onClose} aria-label="Cerrar"><X /></button></div>
        <div style={{ background: C.tab }} className="grid grid-cols-2 p-1 rounded-full mb-4">
          {[['buy', 'Comprar'], ['sell', 'Vender']].map(([k, l]) => <button key={k} onClick={() => { setSide(k); setP(null); }} style={side === k ? { background: C.paper, color: C.accent } : { color: C.muted }} className="py-2 rounded-full font-semibold text-sm min-h-[40px]">{l}</button>)}
        </div>
        <label className="block text-sm font-medium mb-1">Activo</label>
        <input value={symbol} onChange={(e) => { setSymbol(e.target.value.toUpperCase()); setP(null); }} style={{ border: `1px solid ${C.line}` }} className="w-full px-4 py-2.5 rounded-xl font-semibold uppercase mb-3 outline-none" />
        <label className="block text-sm font-medium mb-1">Monto en pesos</label>
        <input type="number" min="1" value={amount} onChange={(e) => { setAmount(e.target.value); setP(null); }} style={{ border: `1px solid ${C.line}` }} className="w-full px-4 py-2.5 rounded-xl font-semibold tabular-nums outline-none" />
        <Muted className="text-xs block mt-1">{side === 'buy' ? `Disponible T0: ${money(ov?.cash?.t0 || 0)}` : pos ? `Tenés ${num(pos.quantity, 0)} u. (${money(pos.value_ars)})` : 'No tenés este activo'}</Muted>
        {!p ? <Btn onClick={go} disabled={busy || !symbol || !(Number(amount) > 0)} className="w-full mt-4">{busy ? 'Validando…' : 'Revisar orden'}</Btn> : (
          <div className="mt-4">
            <div style={{ background: C.mist }} className="rounded-xl p-3 text-sm space-y-1">
              <div className="flex justify-between"><Muted>Operación</Muted><b>{o.side === 'buy' ? 'Compra' : 'Venta'} {num(o.quantity, 0)} {o.symbol}</b></div>
              <div className="flex justify-between"><Muted>Precio límite</Muted><span>{num(o.limit_price)}</span></div>
              <div className="flex justify-between"><Muted>Plazo</Muted><span>{o.settlement_term}</span></div>
              <div className="flex justify-between"><Muted>Monto</Muted><b>{money(o.amount_ars)}</b></div>
            </div>
            {!p.can_execute || o.status !== 'ok' ? <p style={{ color: C.neg }} className="text-sm mt-3 font-semibold">No se puede ejecutar: {o.reason || 'no pasó los controles'}.</p> : (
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
