// Cliente del backend Brújula, con modo demo de respaldo.
// - Servido por el backend (puerto 8766): usa el mismo origen.
// - En desarrollo (localhost:5173): llama a 127.0.0.1:8766, que acepta localhost por CORS.
// - En GitHub Pages u otro sitio: el backend local no acepta ese origen, así que se usa el
//   broker de demo en memoria. La interfaz lo indica con isDemo().
const local = ['localhost', '127.0.0.1'].includes(window.location.hostname);
export const API_BASE = window.location.port === '8766' ? '' : 'http://127.0.0.1:8766';

let demo = !local;
const listeners = new Set();
export const isDemo = () => demo;
export const onModeChange = (fn) => { listeners.add(fn); return () => listeners.delete(fn); };
function setDemo(v) { if (demo !== v) { demo = v; listeners.forEach((fn) => fn(v)); } }

async function real(path, body) {
  const opt = body
    ? { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) }
    : {};
  const res = await fetch(API_BASE + path, opt);
  let data = null;
  try { data = await res.json(); } catch { /* sin JSON */ }
  if (!res.ok) throw new Error((data && (data.error?.message || data.error || data.message)) || `HTTP ${res.status}`);
  return data;
}

let lastTry = 0;
export async function api(path, body) {
  // En la notebook (localhost), si estaba en demo porque el backend no respondía,
  // vuelve a probar el backend cada 4 s y retoma los datos reales en cuanto contesta.
  if (demo && local && !body && Date.now() - lastTry > 4000) {
    lastTry = Date.now();
    try { const r = await real(path, body); setDemo(false); return r; } catch { /* sigue en demo */ }
  }
  if (demo) return mock(path, body);
  try {
    return await real(path, body);
  } catch (e) {
    // Error de red (backend apagado o inaccesible): pasa a demo solo en lecturas.
    if (e instanceof TypeError && !body) { setDemo(true); return mock(path, body); }
    throw e;
  }
}
export function retryBackend() { if (local) setDemo(false); }

export const getHealth = () => api('/health');
export const getOverview = () => api('/v1/sim/overview');
export const getTrace = () => api('/v1/trace');
export const propose = (symbol, side, amount, extra = {}) => {
  const body = { play_id: 'manual', symbol, side };
  if (extra.quantity) body.quantity = Number(extra.quantity); else body.amount = Number(amount);
  if (extra.limit) body.limit_price = Number(extra.limit);
  return api('/v1/event/propose', body);
};
export const getMovers = () => api('/v1/sim/movers');
export const getRadar = () => api('/v1/arb/radar');
export const execute = (proposal_id) => api('/v1/event/execute', { proposal_id, acknowledged: true });
export const cancelOrder = (order_id) => api('/v1/sim/cancel', { order_id });
// Plata quieta: cauciones (tasas de IOL) y fondos (TNA de referencia).
export const getIdle = () => api('/v1/idle/options');
export const idlePropose = (option_id, amount) => api('/v1/idle/propose', { option_id, amount: Number(amount) });
export const idleExecute = (proposal_id) => api('/v1/idle/execute', { proposal_id, acknowledged: true });

// ============================================================================ broker de demo
// Precios: cierre BCBA del 10/12/2026 (los mismos del broker simulado del backend).
export const DEMO_PRICES = {
  GGAL: 4887.5, YPFD: 5885, PAMP: 4457.5, BMA: 9495, BBAR: 5230, SUPV: 1748, TXAR: 691, CEPU: 1871, TGSU2: 7515, VIST: 14250,
  SPY: 20680, QQQ: 24310, AAPL: 29960, MSFT: 25900, NVDA: 9265, GOOGL: 6120, AMZN: 2045, META: 37800, TSLA: 41250,
  MELI: 20690, KO: 18450, WMT: 9310, GLD: 31200, AL30: 84860, GD30: 88120,
};
const TYPES = Object.fromEntries(['GGAL', 'YPFD', 'PAMP', 'BMA', 'BBAR', 'SUPV', 'TXAR', 'CEPU', 'TGSU2', 'VIST'].map((s) => [s, 'Acciones']).concat([['AL30', 'Bonos'], ['GD30', 'Bonos']]));
const BOND = new Set(['AL30', 'GD30']);
const FEE = 0.006;
const S = {
  cash: 1000000, usd: 500, mep: 1670.47,
  pos: { GGAL: { q: 200, avg: 4700 }, YPFD: { q: 100, avg: 5600 }, SPY: { q: 20, avg: 20000 } },
  runs: [], trace: [], proposals: {}, seq: 1000, start: null,
};
const DEMO_IDLE = [
  { id: 'caucion-1', kind: 'caucion', name: 'Caución colocadora a 1 día', tna: 34.5, days: 1, min: 1000, max: null, source: 'demo', note: 'Tasa de ejemplo del modo demo.' },
  { id: 'caucion-2', kind: 'caucion', name: 'Caución colocadora a 3 días', tna: 35.1, days: 3, min: 1000, max: null, source: 'demo', note: 'Tasa de ejemplo del modo demo.' },
  { id: 'fci-IOLCAMA', kind: 'fci', name: 'IOL Cash Management (FCI T0)', tna: 20.9, days: 1, min: 1, max: null, source: 'referencia', note: 'TNA de referencia del 10/12. Rescate inmediato.' },
];
const now = () => new Date().toTimeString().slice(0, 8);
const unit = (sym) => (DEMO_PRICES[sym] || 0) / (BOND.has(sym) ? 100 : 1);
const log = (method, path) => { S.trace.push({ at: now(), method, path, status: 200, ms: 0 }); S.trace = S.trace.slice(-80); };

function equity() {
  const posV = Object.entries(S.pos).reduce((a, [s, p]) => a + p.q * unit(s), 0);
  return posV + S.cash + (S.placed || 0) + S.usd * S.mep;
}

function mock(path, body) {
  const wait = (v) => new Promise((r) => setTimeout(() => r(v), 120));
  if (path === '/health') return wait({ status: 'ok', mode: 'demo', source: 'browser', orders_enabled: true });
  if (path === '/v1/trace') return wait({ calls: [...S.trace] });
  if (path === '/v1/sim/overview') {
    log('GET', '/broker/accounts/AR/balances'); log('GET', '/broker/accounts/AR/positions');
    const eq = equity(); if (S.start === null) S.start = eq;
    return wait({
      mode: 'demo', orders_enabled: true, equity_start_ars: S.start, equity_now_ars: +eq.toFixed(2),
      pnl_ars: +(eq - S.start).toFixed(2), pnl_pct: +(((eq / S.start) - 1) * 100).toFixed(2), usd_valued_at_mep: S.mep,
      cash: { t0: +S.cash.toFixed(2), t1: 0, usd: S.usd },
      positions: Object.entries(S.pos).filter(([, p]) => p.q > 0).map(([s, p]) => ({
        symbol: s, type: TYPES[s] || 'CEDEARs', quantity: p.q, available: p.q, price: DEMO_PRICES[s], avg_price: p.avg,
        value_ars: +(p.q * unit(s)).toFixed(2), pnl_ars: +(p.q * (unit(s) - p.avg / (BOND.has(s) ? 100 : 1))).toFixed(2), protected: false,
      })),
      open_orders: [], protections: [], runs: [...S.runs].reverse(), fx: null, last_error: '', updated_at: new Date().toISOString().slice(0, 19),
    });
  }
  if (path === '/v1/event/propose') {
    const sym = String(body.symbol || '').toUpperCase();
    if (!DEMO_PRICES[sym]) return Promise.reject(new Error(`En el modo demo no hay precio para ${sym}. Probá con ${Object.keys(DEMO_PRICES).slice(0, 6).join(', ')}…`));
    log('GET', `/broker/market-data/${sym}/quote`); log('POST', '/broker/orders/estimate');
    const buy = body.side === 'buy';
    const limit = Number(body.limit_price) || DEMO_PRICES[sym] * (buy ? 1.002 : 0.998);
    const per = limit / (BOND.has(sym) ? 100 : 1);
    const held = S.pos[sym]?.q || 0;
    let qty = body.quantity ? Math.floor(Number(body.quantity)) : Math.floor(Number(body.amount) / per);
    let status = 'ok', reason = '';
    if (!buy) qty = Math.min(qty, held);
    if (qty < 1) { status = 'skipped'; reason = buy ? 'El monto no alcanza para una unidad' : 'No tenés tenencia para vender'; }
    else if (buy && qty * per * (1 + FEE) > S.cash) { status = 'skipped'; reason = 'Efectivo insuficiente'; }
    const id = `pr-demo-${Math.random().toString(16).slice(2, 10)}`;
    const p = {
      proposal_id: id, expires_in_s: 60, play: { id: 'manual', title: `Orden manual ${sym}` },
      orders: [{ symbol: sym, side: body.side, quantity: qty, limit_price: +limit.toFixed(2), amount_ars: +(qty * per).toFixed(2),
        settlement_term: 'T0', status, reason, role: 'manual', currency: 'ARS', amount: +(qty * per).toFixed(2), day_change_pct: 0 }],
      warning: 'Modo demo: broker simulado en el navegador.', checks: [], budget_ars: +(qty * per).toFixed(2),
      breakeven_pct: 1.2, can_execute: status === 'ok', ts: Date.now(),
    };
    S.proposals[id] = p;
    return wait(p);
  }
  if (path === '/v1/event/execute') {
    const p = S.proposals[body.proposal_id];
    if (!p) return Promise.reject(new Error('La propuesta no existe o ya se usó.'));
    delete S.proposals[body.proposal_id];
    if (Date.now() - p.ts > 60000) return Promise.reject(new Error('La propuesta venció.'));
    const o = p.orders[0];
    if (o.status !== 'ok') return Promise.reject(new Error(o.reason));
    log('POST', '/broker/orders');
    const gross = o.amount_ars; const fee = gross * FEE;
    const cur = S.pos[o.symbol] || { q: 0, avg: 0 };
    if (o.side === 'buy') {
      S.cash -= gross + fee;
      cur.avg = (cur.avg * cur.q + o.limit_price * o.quantity) / (cur.q + o.quantity); cur.q += o.quantity;
    } else { S.cash += gross - fee; cur.q -= o.quantity; }
    S.pos[o.symbol] = cur;
    const run = { run_id: `run-${++S.seq}`, play_title: p.play.title, kind: 'manual', status: 'closed', created_at: new Date().toISOString().slice(0, 19),
      orders: [{ ...o, order_id: String(S.seq), status: 'filled', filled_quantity: o.quantity, avg_price: o.limit_price, message: '' }] };
    S.runs.push(run);
    return wait(run);
  }
  if (path === '/v1/sim/movers') {
    const rows = Object.entries(DEMO_PRICES).map(([sym, last], i) => {
      const ch = [1.8, -2.4, 0.6, 3.1, -0.9, -4.2, 2.2, 0.3, -1.4, 1.1, -0.5, 0.8, 1.6][i % 13];
      return { symbol: sym, kind: TYPES[sym] === 'Acciones' ? 'acción' : TYPES[sym] === 'Bonos' ? 'bono' : 'cedear', last, previous_close: +(last / (1 + ch / 100)).toFixed(2), day_change_pct: ch, live: true };
    });
    const sorted = [...rows].sort((a, b) => a.day_change_pct - b.day_change_pct);
    return wait({ updated_at: now(), losers: sorted.slice(0, 3), gainers: sorted.slice(-3).reverse(), rows });
  }
  if (path === '/v1/arb/radar') {
    const r = (id, b, sl) => ({ id, ars_symbol: id, usd_symbol: id + 'D', kind: id === 'AL30' ? 'bono' : 'cedear', status: 'ok', buy_usd: b, sell_usd: sl, mid: (b + sl) / 2, spread_pct: +(((b / sl) - 1) * 100).toFixed(2) });
    const rows = [r('AL30', 1668.7, 1655.2), r('SPY', 1671.9, 1668.4), r('AAPL', 1673.4, 1659.6), r('MELI', 1670.5, 1658.5)];
    return wait({ updated_at: now(), mep_ref: 1668.4, fee_per_side_pct: 0.75, cheapest_buy: { id: 'AL30', rate: 1668.7 }, best_sell: { id: 'SPY', rate: 1668.4 },
      opportunities: [{ buy_via: 'AL30', sell_via: 'SPY', buy_rate: 1668.7, sell_rate: 1668.4, gross_pct: -0.02, net_pct: -2.97, profitable: false }], rows,
      notes: ['Modo demo: tasas de ejemplo.'] });
  }
  if (path === '/v1/sim/cancel') return wait({ order_id: body.order_id, status: 'cancelled' });
  if (path === '/v1/idle/options') {
    log('GET', '/broker/market-data/repos/terms');
    return wait({ cash_t0: +S.cash.toFixed(2), options: DEMO_IDLE, notes: ['Modo demo: tasas de ejemplo.'], orders_enabled: true, updated_at: now() });
  }
  if (path === '/v1/idle/propose') {
    const o = DEMO_IDLE.find((x) => x.id === body.option_id);
    if (!o) return Promise.reject(new Error('Esa opción no existe.'));
    const amt = Number(body.amount) || 0;
    const checks = [];
    if (amt > S.cash) checks.push({ level: 'red', title: 'Saldo', detail: 'El monto supera tu disponible en pesos (T0).' });
    if (amt < o.min) checks.push({ level: 'red', title: 'Mínimo', detail: `El mínimo es ARS ${o.min}.` });
    const fees = o.kind === 'caucion' ? amt * 0.0015 * o.days / 30 * 1.21 : 0;
    const gross = amt * o.tna / 100 * o.days / 365;
    const id = `iq-demo-${Math.random().toString(16).slice(2, 10)}`;
    const p = { proposal_id: id, option: o, amount: amt, fees_ars: +fees.toFixed(2), interest_gross_ars: +gross.toFixed(2),
      interest_net_ars: +(gross - fees).toFixed(2), month_gross_ars: +(amt * o.tna / 100 * 30 / 365).toFixed(2),
      tna_net: amt ? +(((gross - fees) / amt) * 365 / o.days * 100).toFixed(2) : 0, checks, expires_in_s: 120,
      can_execute: !checks.some((c) => c.level === 'red') };
    S.proposals[id] = { ...p, idle: true };
    return wait(p);
  }
  if (path === '/v1/idle/execute') {
    const p = S.proposals[body.proposal_id];
    if (!p || !p.idle) return Promise.reject(new Error('Esa propuesta no existe.'));
    delete S.proposals[body.proposal_id];
    if (!p.can_execute) return Promise.reject(new Error('Esta propuesta no se puede ejecutar.'));
    log('POST', p.option.kind === 'caucion' ? '/broker/repos' : '/broker/mutual-funds/subscriptions');
    S.cash -= p.amount; S.placed = (S.placed || 0) + p.amount;
    return wait({ status: 'sent', kind: p.option.kind, reference: String(++S.seq), amount: p.amount, option: p.option.name, sent_at: now() });
  }
  return Promise.reject(new Error('Ruta no disponible en el modo demo.'));
}
