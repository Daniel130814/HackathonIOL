import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  Eye, EyeOff, Sun, Moon, RefreshCw, ShieldAlert, ShieldCheck, Lock, CheckCircle2, X,
  ArrowRight, Cpu, TrendingUp, TrendingDown, Search, Wallet, AlertTriangle,
} from 'lucide-react';
import { THEMES } from './theme.js';
import * as API from './api.js';

const CONCENTRATION_LIMIT = 30; // % de la cartera a partir del cual se marca riesgo
const REFRESH_MS = 5000;

const num = (v, d = 2) => Number(v || 0).toLocaleString('es-AR', { minimumFractionDigits: d, maximumFractionDigits: d });
const pctStr = (v) => `${v > 0 ? '+' : ''}${num(v, 2)}%`;

export default function Console({ embedded = false }) {
  const [themeKey, setThemeKey] = useState(() => {
    try { return localStorage.getItem('brujula-theme') || 'light'; } catch { return 'light'; }
  });
  const t = THEMES[themeKey];
  const [tab, setTab] = useState('ALL');
  const [hide, setHide] = useState(false);

  // Datos del backend
  const [health, setHealth] = useState(null);
  const [overview, setOverview] = useState(null);
  const [trace, setTrace] = useState([]);
  const [conn, setConn] = useState('connecting'); // connecting | ok | down
  const [lastErr, setLastErr] = useState('');
  const [history, setHistory] = useState([]); // patrimonio de la sesión, muestreado en el front
  const [hoverIdx, setHoverIdx] = useState(null);

  // Operación
  const [search, setSearch] = useState('');
  const [symbol, setSymbol] = useState('GGAL');
  const [side, setSide] = useState('buy');
  const [amount, setAmount] = useState(100000);
  const [proposal, setProposal] = useState(null);
  const [proposing, setProposing] = useState(false);
  const [modalOpen, setModalOpen] = useState(false);
  const [ack, setAck] = useState(false);
  const [secondsLeft, setSecondsLeft] = useState(0);
  const [executing, setExecuting] = useState(false);
  const [lastOrder, setLastOrder] = useState(null);
  const [toasts, setToasts] = useState([]);

  useEffect(() => { try { localStorage.setItem('brujula-theme', themeKey); } catch { /* sin storage */ } }, [themeKey]);

  const toast = useCallback((title, message, tone = 'primary') => {
    const id = Date.now() + Math.random();
    setToasts((p) => [...p.slice(-2), { id, title, message, tone }]);
    setTimeout(() => setToasts((p) => p.filter((x) => x.id !== id)), 4500);
  }, []);

  const money = (v, cur = 'ARS') => {
    if (hide) return cur === 'ARS' ? 'AR$ ••••••••' : 'US$ •••••';
    return (cur === 'ARS' ? 'AR$ ' : 'US$ ') + num(v);
  };

  // ---------------------------------------------------------------- carga
  const refresh = useCallback(async () => {
    try {
      const [h, o] = await Promise.all([API.getHealth(), API.getOverview()]);
      setHealth(h); setOverview(o); setConn('ok'); setLastErr(o.last_error || '');
      setHistory((prev) => {
        const point = { time: (o.updated_at || '').slice(11, 19) || new Date().toTimeString().slice(0, 8), ars: o.equity_now_ars };
        const next = [...prev, point];
        return next.slice(-60);
      });
    } catch (e) {
      setConn('down'); setLastErr(e.message);
    }
    try { const tr = await API.getTrace(); setTrace(tr.calls || []); } catch { /* traza opcional */ }
  }, []);

  const busy = useRef(false);
  busy.current = modalOpen || executing;
  useEffect(() => {
    refresh();
    const id = setInterval(() => { if (!busy.current) refresh(); }, REFRESH_MS);
    return () => clearInterval(id);
  }, [refresh]);

  // Vencimiento de la propuesta (60 s, un solo uso)
  useEffect(() => {
    if (!proposal) return undefined;
    const id = setInterval(() => setSecondsLeft((s) => {
      if (s <= 1) { clearInterval(id); return 0; }
      return s - 1;
    }), 1000);
    return () => clearInterval(id);
  }, [proposal]);

  useEffect(() => {
    if (proposal && secondsLeft === 0 && modalOpen) {
      setModalOpen(false); setProposal(null);
      toast('PROPUESTA VENCIDA', 'Pasaron 60 s. Volvé a validar la orden.', 'danger');
    }
  }, [secondsLeft, proposal, modalOpen, toast]);

  // ---------------------------------------------------------------- derivados
  const positions = overview?.positions || [];
  const equity = overview?.equity_now_ars || 0;
  const weights = useMemo(() => positions
    .map((p) => ({ ...p, weight: equity ? (p.value_ars / equity) * 100 : 0 }))
    .sort((a, b) => b.weight - a.weight), [positions, equity]);
  const cashWeight = equity ? (((overview?.cash?.t0 || 0) + (overview?.cash?.t1 || 0) + (overview?.cash?.usd || 0) * (overview?.usd_valued_at_mep || 0)) / equity) * 100 : 0;
  const maxW = weights[0];
  const riskScore = Math.min(100, Math.round((maxW?.weight || 0) * 2 + weights.filter((w) => !w.protected).length * 5));
  const unprotected = weights.filter((w) => !w.protected && w.weight >= 10);
  const realMode = health && !['mock', 'demo'].includes(health.mode);

  const status = conn === 'down' ? 'CRITICAL'
    : (lastErr || (maxW && maxW.weight > CONCENTRATION_LIMIT) || (health && !health.orders_enabled)) ? 'ALERT' : 'NOMINAL';

  const filtered = weights.filter((p) => p.symbol.toLowerCase().includes(search.toLowerCase()));
  const selected = positions.find((p) => p.symbol === symbol);
  const order = proposal?.orders?.[0];
  const blocked = proposal && (!proposal.can_execute || order?.status !== 'ok');

  // ---------------------------------------------------------------- acciones
  const doPropose = async () => {
    const sym = symbol.trim().toUpperCase();
    if (!sym || !(Number(amount) > 0)) { toast('DATOS INCOMPLETOS', 'Completá el símbolo y un monto mayor a cero.', 'danger'); return; }
    setProposing(true);
    try {
      const p = await API.propose(sym, side, Number(amount));
      setSecondsLeft(p.expires_in_s || 60); setProposal(p); setAck(false); setModalOpen(true);
    } catch (e) { toast('PROPUESTA RECHAZADA', e.message, 'danger'); }
    setProposing(false); refresh();
  };

  const doExecute = async () => {
    if (!proposal || !ack || blocked) return;
    setExecuting(true);
    const id = proposal.proposal_id;
    try {
      const r = await API.execute(id);
      const o = r.orders?.[0] || {};
      setLastOrder({ id: o.order_id, summary: `${o.side === 'buy' ? 'COMPRA' : 'VENTA'} ${o.filled_quantity}/${o.quantity} ${o.symbol} @ ${num(o.avg_price || o.limit_price)}`, status: o.status, time: new Date().toTimeString().slice(0, 8) });
      toast('ORDEN ENVIADA', `#${o.order_id} · ${o.status}${o.message ? ' · ' + o.message : ''}`, o.status === 'filled' ? 'positive' : 'primary');
    } catch (e) { toast('NO SE EJECUTÓ', e.message, 'danger'); }
    setProposal(null); setModalOpen(false); setExecuting(false); refresh();
  };

  const doCancel = async (id) => {
    try { await API.cancelOrder(id); toast('ORDEN CANCELADA', `#${id}`, 'primary'); }
    catch (e) { toast('NO SE PUDO CANCELAR', e.message, 'danger'); }
    refresh();
  };

  const show = (s) => tab === 'ALL' || tab === s;

  // ---------------------------------------------------------------- gráfico
  const svgW = 540, svgH = 185, padX = 14, padY = 16;
  const vals = history.map((h) => h.ars);
  const lo = vals.length ? Math.min(...vals) : 0, hi = vals.length ? Math.max(...vals) : 1;
  const span = hi - lo || Math.max(1, hi * 0.002);
  const pts = history.map((h, i) => ({
    ...h,
    x: padX + (history.length > 1 ? i / (history.length - 1) : 0.5) * (svgW - padX * 2),
    y: svgH - padY - ((h.ars - (lo - span * 0.15)) / (span * 1.3)) * (svgH - padY * 2),
  }));
  const line = pts.map((p, i) => `${i ? 'L' : 'M'} ${p.x.toFixed(1)} ${p.y.toFixed(1)}`).join(' ');
  const area = pts.length ? `${line} L ${pts[pts.length - 1].x.toFixed(1)} ${svgH - padY} L ${pts[0].x.toFixed(1)} ${svgH - padY} Z` : '';
  const hp = pts[hoverIdx ?? pts.length - 1];

  // Últimas llamadas reales a IOL (traza del backend)
  const flow = trace.slice(-4);

  return (
    <div style={{ minHeight: '100vh', backgroundColor: t.bg, color: t.text, fontFamily: "'Inter', system-ui, sans-serif", transition: 'background-color 200ms, color 200ms' }}>
      {/* ============================== HEADER */}
      {!embedded && <header
        style={{ background: themeKey === 'light' ? 'linear-gradient(90deg,#612BFF 0%,#4F1EE6 100%)' : 'linear-gradient(90deg,#1E105E 0%,#3A19A6 55%,#160B42 100%)', borderBottom: themeKey === 'dark' ? '1px solid #3B2B8C' : 'none' }}
        className="sticky top-0 z-30 text-white shadow-md"
      >
        <div className="max-w-7xl mx-auto px-4 sm:px-6 py-3 flex flex-col gap-3">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center gap-3">
              <div style={{ backgroundColor: '#13084E', border: '2px solid rgba(255,255,255,0.22)' }} className="w-10 h-10 rounded-full flex items-center justify-center shrink-0">
                <span className="font-extrabold text-sm"><span style={{ color: '#00E599' }}>i</span>OL</span>
              </div>
              <div>
                <h1 className="text-base sm:text-lg font-bold tracking-tight leading-tight">Brújula · Copiloto de inversión</h1>
                <p className="mono text-[11px] text-white/80 tracking-wider uppercase">
                  {realMode ? 'Simulador IOL' : 'Modo demo'} · órdenes {health?.orders_enabled ? 'habilitadas' : 'desactivadas'} · {t.subtitle}
                </p>
              </div>
            </div>
            <div className="flex items-center gap-2">
              <button onClick={() => setHide((v) => !v)} className="flex items-center gap-1.5 px-3 py-2 rounded-lg text-xs font-semibold bg-white/10 hover:bg-white/20 min-h-[40px]" aria-label={hide ? 'Mostrar montos' : 'Ocultar montos'}>
                {hide ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}<span className="hidden sm:inline">{hide ? 'Mostrar montos' : 'Modo proyector'}</span>
              </button>
              <button onClick={refresh} className="flex items-center gap-1.5 px-3 py-2 rounded-lg text-xs font-semibold bg-white/10 hover:bg-white/20 min-h-[40px]" aria-label="Actualizar">
                <RefreshCw className="w-4 h-4" /><span className="hidden sm:inline">Actualizar</span>
              </button>
              <div className="flex items-center bg-black/20 p-1 rounded-xl border border-white/15">
                <button onClick={() => setThemeKey('light')} className={`flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-xs font-semibold ${themeKey === 'light' ? 'bg-white text-[#13084E]' : 'text-white/80'}`}><Sun className="w-3.5 h-3.5" />Light</button>
                <button onClick={() => setThemeKey('dark')} className={`flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-xs font-semibold ${themeKey === 'dark' ? 'bg-[#00E599] text-[#13084E]' : 'text-white/80'}`}><Moon className="w-3.5 h-3.5" />Dark</button>
              </div>
            </div>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            {[['ALL', 'Todo'], ['DASHBOARD', 'Dashboard'], ['INVESTING', 'Operar'], ['RISK', 'Riesgo y trazas']].map(([id, label]) => (
              <button key={id} onClick={() => setTab(id)} className={`mono px-3.5 py-1.5 rounded-lg text-xs font-semibold tracking-wider uppercase ${tab === id ? 'bg-white text-[#612BFF]' : 'bg-white/10 text-white/85 hover:bg-white/20'}`}>{label}</button>
            ))}
          </div>
        </div>
      </header>}

      {conn === 'down' && (
        <div style={{ backgroundColor: t.dangerBg, borderBottom: `1px solid ${t.dangerBorder}`, color: t.danger }} className="mono text-xs px-4 py-2.5 text-center">
          Backend sin conexión ({lastErr}). Abrí iniciar.bat y dejá esa ventana abierta.
        </div>
      )}

      <main className="max-w-7xl mx-auto px-4 sm:px-6 py-6 grid grid-cols-1 lg:grid-cols-2 gap-5">
        {/* ============================== STAT TILES */}
        {show('DASHBOARD') && (
          <Card t={t} code="#31" title="Patrimonio y saldos" screen="GET /v1/sim/overview" className="lg:col-span-2">
            <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3.5">
              <Tile t={t} accent label="PATRIMONIO TOTAL" value={money(equity)}
                badge={overview ? { text: pctStr(overview.pnl_pct || 0), tone: (overview.pnl_ars || 0) >= 0 ? 'pos' : 'neg' } : null}
                foot={`Resultado sesión: ${money(overview?.pnl_ars || 0)}`} />
              <Tile t={t} label="DISPONIBLE T0 (ARS)" value={money(overview?.cash?.t0)} foot="Listo para operar hoy" footColor={t.positive} />
              <Tile t={t} label="DISPONIBLE T1 (ARS)" value={money(overview?.cash?.t1)} foot="Liquida mañana" />
              <Tile t={t} label="DÓLARES" value={money(overview?.cash?.usd, 'USD')} valueColor={t.primary} foot={`Valuados a MEP ${hide ? '••••' : num(overview?.usd_valued_at_mep)}`} />
            </div>
          </Card>
        )}

        {/* ============================== CHART */}
        {show('DASHBOARD') && (
          <Card t={t} code="#05" title="Evolución del patrimonio en la sesión" screen="muestreo cada 5 s">
            <div style={{ backgroundColor: t.lavenderBg, border: `1px solid ${t.lavenderBorder}` }} className="px-3.5 py-2 rounded-xl mb-3 flex flex-wrap items-center justify-between gap-2 mono text-xs">
              <span style={{ color: t.textMuted }}>HORA: <strong style={{ color: t.text }}>{hp?.time || '—'}</strong></span>
              <span className="font-bold" style={{ color: t.primary }}>{hp ? money(hp.ars) : '—'}</span>
            </div>
            {pts.length < 2 ? (
              <div style={{ color: t.textMuted }} className="h-48 flex items-center justify-center mono text-xs">Juntando datos… el gráfico aparece en unos segundos.</div>
            ) : (
              <svg viewBox={`0 0 ${svgW} ${svgH}`} className="w-full h-48 block select-none" role="img" aria-label="Evolución del patrimonio">
                <defs>
                  <linearGradient id={`area-${themeKey}`} x1="0" y1="0" x2="0" y2="1">
                    <stop offset="0%" stopColor={t.primary} stopOpacity={themeKey === 'light' ? 0.28 : 0.42} />
                    <stop offset="100%" stopColor={t.primary} stopOpacity="0" />
                  </linearGradient>
                </defs>
                {[0.2, 0.5, 0.8].map((r) => <line key={r} x1={padX} x2={svgW - padX} y1={padY + r * (svgH - padY * 2)} y2={padY + r * (svgH - padY * 2)} stroke={t.gridLine} strokeDasharray="4 4" />)}
                <path d={area} fill={`url(#area-${themeKey})`} />
                <path d={line} fill="none" stroke={t.primary} strokeWidth="2.5" strokeLinejoin="round" />
                {hp && <line x1={hp.x} x2={hp.x} y1={padY} y2={svgH - padY} stroke={t.positive} strokeDasharray="3 3" />}
                {pts.map((p, i) => (
                  <g key={i}>
                    <circle cx={p.x} cy={p.y} r={hp === p ? 5 : 2} fill={hp === p ? t.positiveBright : t.surface} stroke={t.primary} strokeWidth="2" />
                    <rect x={p.x - (svgW / pts.length) / 2} y={0} width={svgW / pts.length} height={svgH} fill="transparent" onMouseEnter={() => setHoverIdx(i)} onMouseLeave={() => setHoverIdx(null)} />
                  </g>
                ))}
              </svg>
            )}
            <div style={{ color: t.textMuted }} className="mono flex justify-between text-[10px] mt-1">
              <span>{history[0]?.time || ''}</span><span>PASÁ EL MOUSE PARA INSPECCIONAR</span><span>{history[history.length - 1]?.time || ''}</span>
            </div>
          </Card>
        )}

        {/* ============================== CONCENTRATION */}
        {show('DASHBOARD') && (
          <Card t={t} code="#23/#24" title="Concentración y riesgo" screen="peso sobre el patrimonio">
            <div className="space-y-2.5">
              {weights.length === 0 && <Empty t={t}>Sin posiciones todavía.</Empty>}
              {[...weights, { symbol: 'EFECTIVO', type: 'ARS + USD', weight: cashWeight, protected: true, cash: true }].map((item) => {
                const risk = !item.cash && item.weight > CONCENTRATION_LIMIT;
                const filled = Math.round(Math.min(item.weight, 50) / 50 * 20);
                return (
                  <div key={item.symbol} className="space-y-1">
                    <div className="flex justify-between items-center text-xs mono">
                      <span className="font-bold">{item.symbol} <span style={{ color: t.textMuted }} className="font-normal text-[10px]">· {item.type}{!item.cash && !item.protected ? ' · sin stop' : ''}</span></span>
                      <span style={{ color: risk ? t.danger : t.primary }} className="font-bold">{num(item.weight, 1)}%{risk ? ` · más de ${CONCENTRATION_LIMIT}%` : ''}</span>
                    </div>
                    <div className="grid grid-cols-20 gap-0.5 h-2.5">
                      {Array.from({ length: 20 }).map((_, s) => {
                        const on = s < filled; const c = risk && s >= 12 ? t.danger : t.primary;
                        return <div key={s} style={{ backgroundColor: on ? c : t.surfaceAlt, border: `1px solid ${on ? c : t.border}` }} className="rounded-[2px]" />;
                      })}
                    </div>
                  </div>
                );
              })}
            </div>
            <div style={{ backgroundColor: t.surfaceAlt, border: `1px solid ${t.border}` }} className="p-3 rounded-xl space-y-2 mt-4">
              <div className="flex justify-between items-center mono text-[11px]">
                <span style={{ color: t.textMuted }} className="font-bold uppercase tracking-wider">Índice de riesgo</span>
                <span style={{ color: riskScore < 40 ? t.positive : riskScore < 70 ? t.warning : t.danger }} className="font-bold">
                  {riskScore < 40 ? 'BAJO' : riskScore < 70 ? 'MODERADO' : 'ALTO'} ({riskScore}/100)
                </span>
              </div>
              <div className="grid grid-cols-10 gap-1 h-3">
                {Array.from({ length: 10 }).map((_, i) => {
                  const on = i < Math.round(riskScore / 10); const c = i < 4 ? t.positiveBright : i < 7 ? t.warning : t.danger;
                  return <div key={i} style={{ backgroundColor: on ? c : t.bg, border: `1px solid ${on ? c : t.border}` }} className="rounded-sm" />;
                })}
              </div>
              <p style={{ color: t.textMuted }} className="mono text-[10px]">Se calcula con el mayor peso individual y las posiciones sin stop.</p>
            </div>
          </Card>
        )}

        {/* ============================== STATUS PLATE */}
        {show('DASHBOARD') && (
          <Card t={t} code="#32" title="Estado de la conexión" screen="GET /health" className="lg:col-span-2">
            <StatusPlate t={t} status={status}
              title={`${realMode ? 'SIMULADOR IOL' : 'MODO DEMO'} · ${conn === 'down' ? 'SIN CONEXIÓN' : 'CONECTADO'} (${status})`}
              detail={conn === 'down' ? 'El backend no responde en 127.0.0.1:8766.'
                : lastErr ? `Último error del backend: ${lastErr}`
                : health && !health.orders_enabled ? 'Órdenes desactivadas: el backend está en modo solo lectura.'
                : maxW && maxW.weight > CONCENTRATION_LIMIT ? `${maxW.symbol} concentra ${num(maxW.weight, 1)}% de la cartera.`
                : 'Todo en orden. Las órdenes pasan por los candados del backend.'}
              right={<>
                <Metric t={t} label="ÚLTIMA ACTUALIZACIÓN" value={(overview?.updated_at || '—').slice(11, 19)} />
                <Metric t={t} label="LLAMADAS A IOL" value={String(trace.length)} />
              </>} />
          </Card>
        )}

        {/* ============================== TABLE */}
        {show('INVESTING') && (
          <Card t={t} code="#38/#09" title="Cartera" screen="clic en una fila para operarla" className="lg:col-span-2"
            right={
              <div style={{ backgroundColor: t.surfaceAlt, border: `1px solid ${t.border}` }} className="flex items-center gap-1.5 px-2.5 py-1 rounded-lg">
                <Search className="w-3.5 h-3.5" style={{ color: t.primary }} />
                <input value={search} onChange={(e) => setSearch(e.target.value)} placeholder="Buscar símbolo…" aria-label="Buscar símbolo" className="bg-transparent text-xs outline-none w-32" style={{ color: t.text }} />
              </div>
            }>
            <div className="overflow-x-auto">
              <table className="w-full text-left border-collapse mono text-xs min-w-[640px]">
                <thead>
                  <tr style={{ borderBottom: `1px solid ${t.border}`, color: t.textMuted }} className="text-[10px] tracking-widest uppercase">
                    <th className="py-2.5 px-2">Símbolo</th><th className="py-2.5 px-2 text-right">Cantidad</th><th className="py-2.5 px-2 text-right">Precio</th>
                    <th className="py-2.5 px-2 text-right">Costo prom.</th><th className="py-2.5 px-2 text-right">Valuación</th><th className="py-2.5 px-2 text-right">Resultado</th>
                    <th className="py-2.5 px-2 text-right">Peso</th><th className="py-2.5 px-2 text-right">Estado</th>
                  </tr>
                </thead>
                <tbody>
                  {filtered.map((p) => {
                    const sel = p.symbol === symbol; const up = (p.pnl_ars || 0) >= 0;
                    const pnlPct = p.avg_price ? ((p.price - p.avg_price) / p.avg_price) * 100 : 0;
                    const st = p.weight > CONCENTRATION_LIMIT ? 'CONCENTRADO' : p.protected ? 'PROTEGIDO' : 'SIN STOP';
                    return (
                      <tr key={p.symbol} onClick={() => { setSymbol(p.symbol); setProposal(null); }} style={{ borderBottom: `1px solid ${t.border}`, backgroundColor: sel ? t.lavenderBg : 'transparent' }} className="cursor-pointer">
                        <td className="py-3 px-2"><div className="font-bold flex items-center gap-1.5">{sel && <span style={{ color: t.primary }}>▸</span>}{p.symbol}</div><div style={{ color: t.textMuted }} className="text-[10px] font-sans">{p.type}</div></td>
                        <td className="py-3 px-2 text-right">{num(p.quantity, 0)}</td>
                        <td className="py-3 px-2 text-right font-bold">{num(p.price)}</td>
                        <td className="py-3 px-2 text-right">{num(p.avg_price)}</td>
                        <td className="py-3 px-2 text-right">{money(p.value_ars)}</td>
                        <td className="py-3 px-2 text-right">
                          <span style={{ backgroundColor: up ? t.positiveBg : t.dangerBg, color: up ? t.positive : t.danger, border: `1px solid ${up ? t.positiveBorder : t.dangerBorder}` }} className="inline-flex items-center gap-0.5 px-2 py-0.5 rounded-full font-bold text-[11px]">
                            {up ? <TrendingUp className="w-3 h-3" /> : <TrendingDown className="w-3 h-3" />}{pctStr(pnlPct)}
                          </span>
                        </td>
                        <td className="py-3 px-2 text-right">{num(p.weight, 1)}%</td>
                        <td className="py-3 px-2 text-right"><Badge t={t} tone={st === 'PROTEGIDO' ? 'pos' : st === 'CONCENTRADO' ? 'neg' : 'lav'}>{st}</Badge></td>
                      </tr>
                    );
                  })}
                  {filtered.length === 0 && <tr><td colSpan="8"><Empty t={t}>{positions.length ? 'Ningún símbolo coincide.' : 'Sin posiciones.'}</Empty></td></tr>}
                </tbody>
              </table>
            </div>
          </Card>
        )}

        {/* ============================== TICKET */}
        {show('INVESTING') && (
          <Card t={t} code="#27" title={`Ticket de orden · ${symbol.toUpperCase() || '—'}`} screen="POST /v1/event/propose">
            <div className="space-y-4 mono text-xs">
              <div style={{ backgroundColor: t.surfaceAlt, border: `1px solid ${t.border}` }} className="grid grid-cols-2 p-1 rounded-xl">
                {[['buy', 'COMPRAR', t.positive], ['sell', 'VENDER', t.danger]].map(([id, label, c]) => (
                  <button key={id} onClick={() => { setSide(id); setProposal(null); }} style={{ backgroundColor: side === id ? c : 'transparent', color: side === id ? '#FFFFFF' : t.textMuted }} className="py-2.5 rounded-lg font-bold tracking-wider min-h-[44px]">{label}</button>
                ))}
              </div>
              <div className="grid grid-cols-2 gap-3">
                <Field t={t} label="SÍMBOLO"><input value={symbol} onChange={(e) => { setSymbol(e.target.value.toUpperCase()); setProposal(null); }} className="w-full px-3 py-2.5 rounded-lg font-bold outline-none uppercase" style={{ border: `1px solid ${t.borderStrong}`, backgroundColor: t.surface, color: t.text }} /></Field>
                <Field t={t} label="MONTO EN PESOS"><input type="number" min="1" step="1000" value={amount} onChange={(e) => { setAmount(e.target.value); setProposal(null); }} className="w-full px-3 py-2.5 rounded-lg font-bold outline-none" style={{ border: `1px solid ${t.borderStrong}`, backgroundColor: t.surface, color: t.text }} /></Field>
              </div>
              <div className="flex flex-wrap gap-1.5">
                {[50000, 100000, 250000].map((v) => <Chip key={v} t={t} onClick={() => { setAmount(v); setProposal(null); }}>AR$ {num(v, 0)}</Chip>)}
                {overview?.cash?.t0 > 0 && side === 'buy' && <Chip t={t} onClick={() => { setAmount(Math.floor(overview.cash.t0 * 0.95)); setProposal(null); }}>95% del T0</Chip>}
              </div>
              <div style={{ backgroundColor: t.lavenderBg, border: `1px solid ${t.lavenderBorder}` }} className="p-3 rounded-xl space-y-1.5">
                <Row t={t} k={`PRECIO ACTUAL (${symbol || '—'})`} v={selected ? `AR$ ${num(selected.price)}` : 'se consulta al validar'} />
                <Row t={t} k="TIPO Y PLAZO" v="LÍMITE · T0 (lo fija el backend)" />
                <Row t={t} k="CANTIDAD ESTIMADA" v={selected ? `${num(Math.floor(Number(amount) / selected.price), 0)} u.` : '—'} />
              </div>
              <button onClick={doPropose} disabled={proposing || conn === 'down'} style={{ backgroundColor: t.primary, color: '#FFF', boxShadow: t.glowPrimary, opacity: proposing || conn === 'down' ? 0.5 : 1 }} className="w-full py-3 rounded-xl font-bold text-sm flex items-center justify-center gap-2 min-h-[48px]">
                <ShieldCheck className="w-4 h-4" />{proposing ? 'Validando…' : `Validar y operar ${symbol || ''}`}
              </button>
            </div>
          </Card>
        )}

        {/* ============================== ORDERS / LAST */}
        {show('INVESTING') && (
          <Card t={t} code="#03/#12" title="Órdenes y confirmación" screen="POST /v1/event/execute">
            <div className="space-y-3 text-xs">
              <div style={{ backgroundColor: t.surfaceAlt, border: `1px solid ${t.border}` }} className="p-4 rounded-xl space-y-2">
                <div className="flex items-center gap-2 font-bold mono" style={{ color: t.primary }}><Lock className="w-4 h-4" />NINGUNA ORDEN SIN TU CONFIRMACIÓN</div>
                <p style={{ color: t.textMuted }} className="leading-relaxed">Primero se valida la orden contra el mercado. Después confirmás en una ventana con el detalle. La propuesta es de un solo uso y vence a los 60 s.</p>
              </div>
              {lastOrder && (
                <div style={{ backgroundColor: t.positiveBg, border: `1px solid ${t.positiveBorder}`, color: t.positive }} className="p-3 rounded-xl mono flex items-center justify-between gap-2">
                  <span className="flex items-center gap-1.5 font-bold"><CheckCircle2 className="w-4 h-4" />#{lastOrder.id}: {lastOrder.summary} · {lastOrder.status}</span><span className="text-[10px]">{lastOrder.time}</span>
                </div>
              )}
              <div className="mono text-[10px] font-bold tracking-widest uppercase" style={{ color: t.textMuted }}>Órdenes abiertas</div>
              {(overview?.open_orders || []).length === 0 ? <Empty t={t}>No hay órdenes abiertas.</Empty> : (overview.open_orders.map((o) => (
                <div key={o.order_id} style={{ border: `1px solid ${t.border}`, backgroundColor: t.surfaceAlt }} className="p-3 rounded-xl flex items-center justify-between gap-2 mono">
                  <div><b>{o.side === 'buy' ? 'COMPRA' : 'VENTA'} {num(o.quantity, 0)} {o.symbol}</b><div style={{ color: t.textMuted }} className="text-[10px]">#{o.order_id} · límite {num(o.limit_price ?? o.price)} · {o.status || 'abierta'}</div></div>
                  <button onClick={() => doCancel(o.order_id)} style={{ border: `1px solid ${t.danger}`, color: t.danger }} className="px-3 py-1.5 rounded-lg text-[11px] font-bold min-h-[36px]">Cancelar</button>
                </div>
              )))}
            </div>
          </Card>
        )}

        {/* ============================== LOGIC FLOW (traza real) */}
        {show('RISK') && (
          <Card t={t} code="#19" title="Últimas llamadas a la API de IOL" screen="GET /v1/trace" className="lg:col-span-2">
            {flow.length === 0 ? <Empty t={t}>Todavía no hay llamadas registradas.</Empty> : (
              <div className="grid grid-cols-1 sm:grid-cols-4 gap-3">
                {flow.map((c, i) => {
                  const ok = c.status < 400; const exec = c.method !== 'GET';
                  return (
                    <div key={i} className="flex items-center">
                      <div style={{ backgroundColor: t.surfaceAlt, border: `1.5px solid ${ok ? (exec ? t.primary : t.border) : t.danger}` }} className="w-full p-3 rounded-xl mono">
                        <div className="flex items-center justify-between text-[10px] mb-1">
                          <span style={{ color: exec ? t.danger : t.primary }} className="font-bold">{c.method}</span>
                          <span style={{ color: ok ? t.positive : t.danger }} className="font-bold">[{c.status}]</span>
                        </div>
                        <div className="text-[11px] font-bold break-all">{c.path}</div>
                        <div style={{ color: t.textMuted }} className="text-[10px] mt-1">{c.at} · {c.ms} ms</div>
                      </div>
                      {i < flow.length - 1 && <ArrowRight className="w-4 h-4 mx-1 shrink-0 hidden sm:block" style={{ color: t.textMuted }} />}
                    </div>
                  );
                })}
              </div>
            )}
            <div style={{ backgroundColor: themeKey === 'light' ? '#13084E' : '#0B0624', border: `1px solid ${t.borderStrong}` }} className="mt-4 p-3.5 rounded-xl mono text-xs">
              <div className="flex items-center gap-1.5 text-[10px] text-[#A19BC4] mb-1.5 uppercase tracking-wider"><Cpu className="w-3.5 h-3.5 text-[#00E599]" />Traza completa (últimas 15)</div>
              <div className="max-h-56 overflow-y-auto space-y-1">
                {trace.slice(-15).reverse().map((c, i) => (
                  <div key={i} className="flex gap-3 flex-wrap text-[11px]">
                    <span className="text-[#A19BC4]">{c.at}</span><span className="text-[#F5F4FF] w-12">{c.method}</span>
                    <span className="text-[#00E599] flex-1 break-all">{c.path}</span><span className={c.status < 400 ? 'text-[#00E599]' : 'text-[#FF4D6D]'}>{c.status}</span>
                  </div>
                ))}
              </div>
            </div>
          </Card>
        )}

        {/* ============================== ALERTS (derivadas de datos reales) */}
        {show('RISK') && (
          <Card t={t} code="#02" title="Alertas de la cartera" screen="calculadas con tus datos" className="lg:col-span-2">
            <div className="grid grid-cols-1 md:grid-cols-2 gap-3 text-xs">
              {(overview?.cash?.t0 || 0) > 0 && (
                <Alert t={t} tone="lav" icon={<Wallet className="w-4 h-4" />} title="EFECTIVO DISPONIBLE EN T0">
                  Tenés <strong className="mono">{money(overview.cash.t0)}</strong> sin invertir ({num(cashWeight, 1)}% del patrimonio contando dólares).
                </Alert>
              )}
              {maxW && maxW.weight > CONCENTRATION_LIMIT && (
                <Alert t={t} tone="neg" icon={<ShieldAlert className="w-4 h-4" />} title="CONCENTRACIÓN ELEVADA">
                  <strong className="mono">{maxW.symbol}</strong> pesa <strong className="mono">{num(maxW.weight, 1)}%</strong> de tu cartera, por encima del {CONCENTRATION_LIMIT}%.
                </Alert>
              )}
              {unprotected.length > 0 && (
                <Alert t={t} tone="warn" icon={<AlertTriangle className="w-4 h-4" />} title="POSICIONES SIN STOP">
                  {unprotected.map((u) => u.symbol).join(', ')} no tienen stop loss activo y pesan más del 10% cada una.
                </Alert>
              )}
              {lastErr && (
                <Alert t={t} tone="neg" icon={<ShieldAlert className="w-4 h-4" />} title="ERROR DEL BACKEND">{lastErr}</Alert>
              )}
              {!(maxW && maxW.weight > CONCENTRATION_LIMIT) && unprotected.length === 0 && !lastErr && (
                <Alert t={t} tone="pos" icon={<CheckCircle2 className="w-4 h-4" />} title="SIN ALERTAS">La cartera no tiene concentraciones ni posiciones grandes sin proteger.</Alert>
              )}
            </div>
          </Card>
        )}
      </main>

      {/* ============================== MODAL DE CONFIRMACIÓN */}
      {modalOpen && proposal && (
        <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-[#13084E]/75 backdrop-blur-sm" role="dialog" aria-modal="true" aria-label="Confirmar orden">
          <div style={{ backgroundColor: t.surface, border: `1.5px solid ${t.primary}`, boxShadow: t.shadow }} className="w-full max-w-md rounded-2xl overflow-hidden">
            <div style={{ background: 'linear-gradient(90deg,#612BFF 0%,#4F1EE6 100%)' }} className="px-5 py-3.5 text-white flex items-center justify-between">
              <div className="flex items-center gap-2 mono text-xs font-bold tracking-wider uppercase"><ShieldCheck className="w-4 h-4 text-[#00E599]" />Confirmar orden · vence en {secondsLeft}s</div>
              <button onClick={() => { setModalOpen(false); setProposal(null); }} aria-label="Cerrar" className="text-white/80 hover:text-white"><X className="w-4 h-4" /></button>
            </div>
            <div className="p-5 space-y-4 mono text-xs">
              <div style={{ backgroundColor: t.surfaceAlt, border: `1px solid ${t.border}` }} className="p-3.5 rounded-xl space-y-2">
                <Row t={t} k="OPERACIÓN" v={`${order?.side === 'buy' ? 'COMPRA' : 'VENTA'} ${num(order?.quantity, 0)} ${order?.symbol}`} bold />
                <Row t={t} k="PRECIO LÍMITE" v={`AR$ ${num(order?.limit_price)}`} />
                <Row t={t} k="PLAZO" v={order?.settlement_term} />
                <Row t={t} k="PUNTO DE EQUILIBRIO" v={pctStr(proposal.breakeven_pct || 0)} />
                <div style={{ borderTop: `1px solid ${t.border}` }} className="pt-2 flex justify-between text-sm font-bold">
                  <span>MONTO</span><span style={{ color: t.primary }}>{money(order?.amount_ars ?? order?.amount)}</span>
                </div>
              </div>
              {proposal.warning && <p style={{ color: t.textMuted }}>{proposal.warning}</p>}
              {blocked ? (
                <div style={{ backgroundColor: t.dangerBg, border: `1px solid ${t.dangerBorder}`, color: t.danger }} className="p-3 rounded-xl font-bold">
                  No se puede ejecutar: {order?.reason || 'la propuesta no pasó los controles del backend'}.
                </div>
              ) : (
                <label style={{ backgroundColor: ack ? t.positiveBg : t.lavenderBg, border: `1px solid ${ack ? t.positiveBorder : t.lavenderBorder}` }} className="flex items-start gap-3 p-3 rounded-xl cursor-pointer select-none font-sans">
                  <input type="checkbox" checked={ack} onChange={(e) => setAck(e.target.checked)} className="mt-0.5 accent-[#612BFF] w-5 h-5" />
                  <span className="text-xs leading-relaxed">Revisé la orden y autorizo enviarla {realMode ? 'al simulador de IOL' : 'al broker de demo'}.</span>
                </label>
              )}
              <div className="grid grid-cols-2 gap-2.5">
                <button onClick={() => { setModalOpen(false); setProposal(null); }} style={{ border: `1px solid ${t.border}`, color: t.text }} className="py-2.5 rounded-xl font-bold min-h-[44px]">Cancelar</button>
                <button disabled={!ack || blocked || executing} onClick={doExecute}
                  style={{ backgroundColor: ack && !blocked ? t.primary : t.surfaceAlt, color: ack && !blocked ? '#FFF' : t.textMuted, border: `1px solid ${ack && !blocked ? t.primary : t.border}`, cursor: ack && !blocked ? 'pointer' : 'not-allowed' }}
                  className="py-2.5 rounded-xl font-bold min-h-[44px]">{executing ? 'Enviando…' : 'Confirmar orden'}</button>
              </div>
            </div>
          </div>
        </div>
      )}

      {/* ============================== TOASTS */}
      <div className="fixed bottom-4 right-4 z-50 flex flex-col gap-2 w-80 max-w-[calc(100vw-2rem)]" aria-live="polite">
        {toasts.map((x) => {
          const c = x.tone === 'positive' ? t.positive : x.tone === 'danger' ? t.danger : t.primary;
          return (
            <div key={x.id} style={{ backgroundColor: t.surface, border: `1px solid ${t.border}`, borderLeft: `4px solid ${c}`, boxShadow: t.shadow }} className="p-3.5 rounded-xl text-xs">
              <div style={{ color: c }} className="mono font-bold text-[11px] tracking-wider uppercase">{x.title}</div>
              <div style={{ color: t.text }} className="mt-0.5">{x.message}</div>
            </div>
          );
        })}
      </div>
    </div>
  );
}

// ============================================================================ componentes
function Card({ t, code, title, screen, right, children, className = '' }) {
  return (
    <section style={{ backgroundColor: t.surface, border: `1px solid ${t.border}`, boxShadow: t.shadow }} className={`relative rounded-2xl flex flex-col overflow-hidden ${className}`}>
      <span style={{ borderColor: t.bracket }} className="pointer-events-none absolute top-0 left-0 w-2.5 h-2.5 border-t-2 border-l-2 rounded-tl-2xl opacity-70" />
      <span style={{ borderColor: t.bracket }} className="pointer-events-none absolute top-0 right-0 w-2.5 h-2.5 border-t-2 border-r-2 rounded-tr-2xl opacity-70" />
      <div style={{ borderBottom: `1px solid ${t.border}`, backgroundColor: t.surfaceAlt }} className="px-4 py-2.5 flex flex-wrap items-center justify-between gap-2">
        <div className="flex items-center gap-2">
          <span style={{ backgroundColor: t.lavenderBg, color: t.primary, border: `1px solid ${t.lavenderBorder}` }} className="mono text-[10px] font-bold px-1.5 py-0.5 rounded-md">{code}</span>
          <h2 className="text-xs sm:text-sm font-bold tracking-tight">{title}</h2>
          {screen && <span style={{ color: t.textMuted }} className="mono text-[10px] hidden sm:inline">// {screen}</span>}
        </div>
        {right}
      </div>
      <div className="p-4 flex-1">{children}</div>
    </section>
  );
}

function Tile({ t, label, value, foot, footColor, badge, accent, valueColor }) {
  const bc = badge?.tone === 'neg' ? [t.dangerBg, t.danger, t.dangerBorder] : [t.positiveBg, t.positive, t.positiveBorder];
  return (
    <div style={{ backgroundColor: accent ? t.lavenderBg : t.surfaceAlt, border: `1px solid ${accent ? t.lavenderBorder : t.border}` }} className="p-4 rounded-xl flex flex-col justify-between">
      <div className="flex items-center justify-between gap-2">
        <span style={{ color: t.textMuted }} className="mono text-[10px] font-bold tracking-widest uppercase">{label}</span>
        {badge && <span style={{ backgroundColor: bc[0], color: bc[1], border: `1px solid ${bc[2]}` }} className="mono text-[10px] font-bold px-2 py-0.5 rounded-full">{badge.text}</span>}
      </div>
      <div style={{ color: valueColor || t.text }} className="mono text-xl sm:text-2xl font-bold mt-2 break-all">{value}</div>
      <span style={{ color: footColor || t.textMuted }} className="mono text-[10px] mt-2">{foot}</span>
    </div>
  );
}

function StatusPlate({ t, status, title, detail, right }) {
  const [bg, br, dot] = status === 'NOMINAL' ? [t.positiveBg, t.positiveBorder, t.positive] : status === 'ALERT' ? [t.warningBg, t.warningBorder, t.warning] : [t.dangerBg, t.dangerBorder, t.danger];
  return (
    <div style={{ backgroundColor: bg, border: `1px solid ${br}` }} className="p-4 rounded-xl flex flex-wrap items-center justify-between gap-4">
      <div className="flex items-center gap-3">
        <div style={{ backgroundColor: dot }} className="w-3 h-3 rounded-full animate-pulse shrink-0" />
        <div><div className="mono text-xs sm:text-sm font-bold tracking-wider uppercase">{title}</div><div style={{ color: t.textMuted }} className="mono text-[11px]">{detail}</div></div>
      </div>
      <div className="flex items-center gap-5 mono text-xs">{right}</div>
    </div>
  );
}

const Metric = ({ t, label, value }) => <div><span style={{ color: t.textMuted }} className="block text-[10px]">{label}</span><strong>{value}</strong></div>;
const Row = ({ t, k, v, bold }) => <div className="flex justify-between gap-3"><span style={{ color: t.textMuted }}>{k}</span><span className={bold ? 'font-bold' : ''}>{v}</span></div>;
const Field = ({ t, label, children }) => <label className="block"><span style={{ color: t.textMuted }} className="block text-[10px] font-bold mb-1.5">{label}</span>{children}</label>;
const Empty = ({ t, children }) => <div style={{ color: t.textMuted }} className="mono text-xs py-4">{children}</div>;
const Chip = ({ t, onClick, children }) => <button onClick={onClick} style={{ backgroundColor: t.lavenderBg, border: `1px solid ${t.lavenderBorder}`, color: t.primary }} className="px-2.5 py-1.5 rounded-full text-[11px] font-medium">{children}</button>;

function Badge({ t, tone, children }) {
  const [bg, c, br] = tone === 'pos' ? [t.positiveBg, t.positive, t.positiveBorder] : tone === 'neg' ? [t.dangerBg, t.danger, t.dangerBorder] : [t.lavenderBg, t.primary, t.lavenderBorder];
  return <span style={{ backgroundColor: bg, color: c, border: `1px solid ${br}` }} className="px-2 py-0.5 rounded-md text-[10px] font-bold">{children}</span>;
}

function Alert({ t, tone, icon, title, children }) {
  const [bg, br, c] = tone === 'neg' ? [t.dangerBg, t.dangerBorder, t.danger] : tone === 'warn' ? [t.warningBg, t.warningBorder, t.warning] : tone === 'pos' ? [t.positiveBg, t.positiveBorder, t.positive] : [t.lavenderBg, t.lavenderBorder, t.primary];
  return (
    <div style={{ backgroundColor: bg, border: `1px solid ${br}` }} className="p-3.5 rounded-xl space-y-1.5">
      <div className="flex items-center gap-1.5 mono font-bold text-[11px] uppercase" style={{ color: c }}>{icon}{title}</div>
      <p className="leading-relaxed">{children}</p>
    </div>
  );
}
