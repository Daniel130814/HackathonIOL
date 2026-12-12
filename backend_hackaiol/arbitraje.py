"""Radar de dólar implícito y rulos.

Cada bono o CEDEAR cotiza en pesos y en dólares MEP (la especie D). El cociente entre las dos
puntas es un dólar implícito, y cada instrumento tiene el suyo:
- Comprar dólares por un par: comprás la especie en pesos y vendés la D. El dólar te cuesta la
  punta vendedora en pesos sobre la punta compradora en dólares.
- Vender dólares por un par: comprás la D y vendés en pesos. Te pagan la punta compradora en pesos
  sobre la punta vendedora en dólares.
Si un par vende el dólar más barato de lo que otro lo paga, el rulo (pesos → dólares → pesos) gana
la diferencia menos cuatro comisiones. En el simulador, las noticias mueven cada especie por su
lado, y ahí aparecen esas diferencias.
"""
import json
import math
import statistics
import threading
import time
from datetime import date, datetime

import config
from iol_api import IOLApiError

MODES = ("rulo", "buy_usd", "sell_usd")
CROSS_MSG = "El simulador no deja cruzar especies: comprar en pesos y vender en dólares, o al revés, da error 422. Los rulos y la compra o venta de dólares están desactivados; el radar queda como información."
LEGS = ("leg1", "leg2", "leg3", "leg4")


def factor(symbol):
    return config.BOND_PRICE_FACTOR if symbol in config.KNOWN_BONDS else 1


def money(value, decimals=2):
    """1234567.8 -> '1.234.567,80' (formato es-AR)."""
    text = f"{value:,.{decimals}f}"
    return text.replace(",", "_").replace(".", ",").replace("_", ".")


def signed_pct(value):
    return f"{value:+.2f}%".replace(".", ",")


def load_pairs(path):
    data = json.loads(path.read_text(encoding="utf-8"))
    return [{"id": p["id"], "ars": p["ars"], "usd": p["usd"], "ccl": p.get("ccl"), "kind": p.get("kind")}
            for p in data.get("pairs") or []]


def sweep(levels, qty, edge, buy):
    """Precio límite y cantidad disponible sin pasar de `edge`. Los niveles vienen del mejor al
    peor. Con qty=None devuelve todo lo que hay dentro de la banda."""
    taken, price = 0.0, None
    for level in levels:
        if (level["price"] > edge) if buy else (level["price"] < edge):
            break
        taken += level["size"]
        price = level["price"]
        if qty is not None and taken >= qty:
            break
    return price, taken


def fx_rates(ars_book, usd_book, f_ars=1, f_usd=1):
    """Dólar implícito de un par con las mejores puntas, y cuántos dólares hay en esas puntas."""
    out = {"buy_usd": None, "sell_usd": None, "mid": None, "depth_buy_usd": 0.0, "depth_sell_usd": 0.0}
    a_ask = ars_book["asks"][0] if ars_book["asks"] else None
    a_bid = ars_book["bids"][0] if ars_book["bids"] else None
    u_ask = usd_book["asks"][0] if usd_book["asks"] else None
    u_bid = usd_book["bids"][0] if usd_book["bids"] else None
    if a_ask and u_bid:
        out["buy_usd"] = (a_ask["price"] / f_ars) / (u_bid["price"] / f_usd)
        out["depth_buy_usd"] = min(a_ask["size"], u_bid["size"]) * u_bid["price"] / f_usd
    if a_bid and u_ask:
        out["sell_usd"] = (a_bid["price"] / f_ars) / (u_ask["price"] / f_usd)
        out["depth_sell_usd"] = min(a_bid["size"], u_ask["size"]) * u_ask["price"] / f_usd
    if a_ask and a_bid and u_ask and u_bid:
        out["mid"] = ((a_ask["price"] + a_bid["price"]) / 2 / f_ars) / ((u_ask["price"] + u_bid["price"]) / 2 / f_usd)
    elif out["buy_usd"] or out["sell_usd"]:
        out["mid"] = out["buy_usd"] or out["sell_usd"]
    return out


def rulo_net(buy_rate, sell_rate, fee):
    """Rendimiento neto de pesos → dólares → pesos, con cuatro comisiones."""
    return sell_rate / buy_rate * ((1 - fee) / (1 + fee)) ** 2 - 1


class ArbitrageMixin:
    """Se mezcla con Engine: usa broker, lock, cache, _store, _send, _follow y _cancel_leftovers."""

    # ================================================================== estado
    def _arb_init(self):
        path = self.data_dir / "arbitraje.json"
        if not path.exists():
            path = config.DATA_DIR / "arbitraje.json"
        self.arb_pairs = load_pairs(path)
        self.base_of, self.usd_symbols = {}, set()
        for pair in self.arb_pairs:
            for leg in ("usd", "ccl"):
                if pair[leg]:
                    self.base_of[pair[leg]] = pair["ars"]
                    self.usd_symbols.add(pair[leg])
        self._arb_lock = threading.Lock()
        self._arb_done = threading.Event()
        self._arb_done.set()
        self._arb_cache, self._arb_ts, self._arb_scanning = None, 0.0, False
        self._arb_missing, self._today_seen = {}, {}
        self.fee_seen = None

    def base(self, symbol):
        """En el mercado real AL30D y AL30C son el mismo título que AL30. En el simulador de la
        HackaIOL no: cada especie es una tenencia aparte, así que sin cruce cada una es su propia base."""
        return self.base_of.get(symbol, symbol) if config.CROSS_SPECIES else symbol

    def sibling_species(self, symbol):
        """Las otras especies del mismo bono o CEDEAR (AL30 -> AL30D, AL30C)."""
        root = self.base_of.get(symbol, symbol)
        return {s for s, b in self.base_of.items() if b == root} | {root} - {symbol}

    def currency(self, symbol):
        return "USD" if symbol in self.usd_symbols else "ARS"

    def fee_rate(self):
        return self.fee_seen if self.fee_seen is not None else config.FEE_PER_SIDE

    def _learn_fee(self, estimate):
        # Solo aprende comisiones creíbles: un cero por un campo mal leído inventaría rulos rentables.
        if estimate["amount"] > 0 and estimate["fees"] / estimate["amount"] >= 0.0005:
            self.fee_seen = estimate["fees"] / estimate["amount"]

    @staticmethod
    def _stamp_today(stamp):
        today = date.today()
        stamp = str(stamp or "")
        return today.isoformat() in stamp or today.strftime("%d/%m/%Y") in stamp

    def _symbol_today(self, symbol, book):
        """Mismo candado que el resto del motor: solo cuentan puntas con fecha de hoy."""
        if self.broker.mode == "mock" or not config.DATE_GUARD:
            return True
        if self._stamp_today(book.get("updated")) or self._today_seen.get(symbol) == date.today().isoformat():
            return True
        cached = self.cache.get(symbol)
        if cached and time.time() - cached["at"] < 120:
            stamp = cached["updated"]
        else:
            try:
                stamp = self.refresh_quote(symbol, "T0")["updated"]
            except IOLApiError:
                return False
        if self._stamp_today(stamp):
            self._today_seen[symbol] = date.today().isoformat()
            return True
        return False

    # ================================================================== radar
    def radar(self, force=False):
        """Devuelve el último escaneo. Si tiene más de 20 s, lanza otro en segundo plano. Con
        force=True (o si no hay ninguno) espera a que termine."""
        start = False
        with self._arb_lock:
            stale = self._arb_cache is None or time.time() - self._arb_ts > config.ARB_TTL_S
            if (force or stale) and not self._arb_scanning:
                self._arb_scanning, start = True, True
                self._arb_done.clear()
        if start:
            threading.Thread(target=self._arb_scan_safe, name="radar", daemon=True).start()
        if force or self._arb_cache is None:
            self._arb_done.wait(config.ARB_SCAN_TIMEOUT_S)
        with self._arb_lock:
            data = dict(self._arb_cache) if self._arb_cache else {
                "updated_at": None, "mep_ref": None, "fee_per_side_pct": round(self.fee_rate() * 100, 2),
                "fee_source": "estimada", "cheapest_buy": None, "best_sell": None, "opportunities": [],
                "rows": [], "notes": ["Todavía no hay escaneo."]}
            data["scanning"] = self._arb_scanning
            data["age_s"] = round(time.time() - self._arb_ts) if self._arb_cache else None
        return data

    def _arb_scan_safe(self):
        try:
            self._arb_scan()
        except Exception as exc:   # el radar no tumba el servidor; el error queda a la vista
            self.last_error = f"Radar: {exc}"
        finally:
            with self._arb_lock:
                self._arb_scanning = False
            self._arb_done.set()

    def _arb_pause(self):
        if self.broker.mode != "mock":
            time.sleep(config.ARB_READ_GAP_S)

    def _arb_scan(self):
        known = getattr(self.broker, "last", None)   # el broker simulado solo tiene algunas especies
        rows = [self._arb_row(pair) for pair in self.arb_pairs
                if known is None or (pair["ars"] in known and pair["usd"] in known)]
        ok = [r for r in rows if r["status"] == "ok"]
        mids = [r["mid"] for r in ok if r["mid"] and r["kind"] != "cable"]   # el MEP de referencia no mezcla cable
        mep = statistics.median(mids) if mids else None
        fee = self.fee_rate()
        for row in rows:
            if mep and row["mid"]:
                row["vs_mep_pct"] = round((row["mid"] / mep - 1) * 100, 2)
        buyers = [r for r in ok if r["buy_usd"]]
        sellers = [r for r in ok if r["sell_usd"]]
        combos = []
        for a in buyers:
            for b in sellers:
                if a["id"] == b["id"]:
                    continue
                net = rulo_net(a["buy_usd"], b["sell_usd"], fee) * 100
                combos.append({"buy_via": a["id"], "sell_via": b["id"], "buy_rate": round(a["buy_usd"], 2),
                               "sell_rate": round(b["sell_usd"], 2),
                               "gross_pct": round((b["sell_usd"] / a["buy_usd"] - 1) * 100, 2),
                               "net_pct": round(net, 2),
                               "max_usd": round(min(a["depth_buy_usd"], b["depth_sell_usd"]), 2),
                               "profitable": config.CROSS_SPECIES and net >= config.ARB_MIN_NET_PCT})   # sin cruce no hay rulo
        combos.sort(key=lambda c: -c["net_pct"])
        cheapest = min(buyers, key=lambda r: r["buy_usd"]) if buyers else None
        richest = max(sellers, key=lambda r: r["sell_usd"]) if sellers else None
        for row in rows:
            for key in ("buy_usd", "sell_usd", "mid", "ccl", "depth_buy_usd", "depth_sell_usd"):
                if row[key] is not None:
                    row[key] = round(row[key], 2)
        rows.sort(key=lambda r: (r["status"] != "ok", r["buy_usd"] or float("inf")))
        notes = [f"Comisión usada: {money(fee * 100)}% por lado ({'vista en IOL' if self.fee_seen is not None else 'estimada'}). "
                 f"Un rulo paga cuatro."]
        if not config.CROSS_SPECIES:
            notes.insert(0, CROSS_MSG)
        cable = {r["id"] for r in ok if r["kind"] == "cable"}
        if config.CROSS_SPECIES and cable & {(richest or {}).get("id"), (cheapest or {}).get("id"),
                    (combos[0]["sell_via"] if combos else None), (combos[0]["buy_via"] if combos else None)}:
            notes.append("Ojo: AL30C y GD30C son dólar cable. En el mercado real no se paga con dólares MEP; "
                         "probalo chico primero: si el simulador rechaza la compra, no se mueve nada.")
        if config.CROSS_SPECIES and combos and not combos[0]["profitable"]:
            notes.append(f"Sin rulo rentable: la mejor diferencia entre puertas es {signed_pct(combos[0]['gross_pct'])} "
                         f"y las comisiones se llevan cerca de {money((1 - ((1 - fee) / (1 + fee)) ** 2) * 100)}%.")
        result = {"updated_at": datetime.now().strftime("%H:%M:%S"), "mep_ref": round(mep, 2) if mep else None,
                  "fee_per_side_pct": round(fee * 100, 2),
                  "fee_source": "iol" if self.fee_seen is not None else "estimada",
                  "cheapest_buy": {"id": cheapest["id"], "rate": cheapest["buy_usd"],
                                   "vs_mep_pct": round((cheapest["buy_usd"] / mep - 1) * 100, 2) if mep else None}
                  if cheapest else None,
                  "best_sell": {"id": richest["id"], "rate": richest["sell_usd"],
                                "vs_mep_pct": round((richest["sell_usd"] / mep - 1) * 100, 2) if mep else None}
                  if richest else None,
                  "opportunities": combos[:5], "rows": rows, "notes": notes}
        with self._arb_lock:
            self._arb_cache, self._arb_ts = result, time.time()
        return result

    def _arb_row(self, pair):
        row = {"id": pair["id"], "ars_symbol": pair["ars"], "usd_symbol": pair["usd"],
               "kind": pair.get("kind") or ("bono" if factor(pair["ars"]) > 1 else "cedear"), "status": "ok", "reason": "",
               "buy_usd": None, "sell_usd": None, "mid": None, "spread_pct": None, "depth_buy_usd": 0.0,
               "depth_sell_usd": 0.0, "ccl": None, "canje_pct": None, "vs_mep_pct": None}
        now = time.time()
        if any(self._arb_missing.get(s, 0) > now for s in (pair["ars"], pair["usd"])):
            return {**row, "status": "no_disponible", "reason": "Sin cotización: se reintenta en 2 minutos"}
        books = {}
        for leg in ("ars", "usd"):
            try:
                books[leg] = self.broker.depth(pair[leg], "T0")
            except IOLApiError as exc:
                self._arb_missing[pair[leg]] = now + 120
                return {**row, "status": "no_disponible", "reason": f"{pair[leg]}: {exc}"}
            self._arb_pause()
        if not all(books[leg]["bids"] or books[leg]["asks"] for leg in books):
            return {**row, "status": "sin_puntas", "reason": "Sin puntas en contado inmediato"}
        if not all(self._symbol_today(pair[leg], books[leg]) for leg in books):
            return {**row, "status": "sin_puntas_hoy", "reason": "Las puntas no son de hoy: no parece el simulador"}
        row.update(fx_rates(books["ars"], books["usd"], factor(pair["ars"]), factor(pair["usd"])))
        if row["buy_usd"] is None and row["sell_usd"] is None:
            return {**row, "status": "sin_puntas", "reason": "Falta una punta para armar el dólar"}
        if row["buy_usd"] and row["sell_usd"]:
            row["spread_pct"] = round((row["buy_usd"] / row["sell_usd"] - 1) * 100, 2)
        if pair["ccl"] and self._arb_missing.get(pair["ccl"], 0) <= now and row["mid"]:
            try:
                ccl_book = self.broker.depth(pair["ccl"], "T0")
                self._arb_pause()
                ccl = fx_rates(books["ars"], ccl_book, factor(pair["ars"]), factor(pair["ccl"]))["mid"]
                if ccl:
                    row["ccl"], row["canje_pct"] = ccl, round((ccl / row["mid"] - 1) * 100, 2)
            except IOLApiError:
                self._arb_missing[pair["ccl"]] = now + 120
        return row

    def _fx_hint(self):
        """Para jugadas que dolarizan: dónde está hoy el dólar más barato, si el radar está fresco."""
        cache = self._arb_cache
        if not config.CROSS_SPECIES or not cache or time.time() - self._arb_ts > 120 or not cache.get("cheapest_buy"):
            return None
        best = cache["cheapest_buy"]
        vs = f" ({signed_pct(best['vs_mep_pct'])} vs el MEP de referencia)" if best.get("vs_mep_pct") is not None else ""
        return {"level": "green", "title": "Dólar más barato",
                "detail": f"La puerta más barata para comprar dólares ahora es {best['id']}, a "
                          f"{money(best['rate'])}{vs}. Está en el Radar."}

    # ================================================================== propuesta
    def propose_fx(self, body):
        from engine import EngineError   # import tardío: engine importa este módulo

        mode = str(body.get("mode") or "rulo")
        if mode not in MODES:
            raise EngineError("El modo tiene que ser rulo, buy_usd o sell_usd.")
        if not config.CROSS_SPECIES:
            raise EngineError(CROSS_MSG, 409)
        pairs = {p["id"]: p for p in self.arb_pairs}
        buy_via = str(body.get("buy_via") or "").upper() or None
        sell_via = str(body.get("sell_via") or "").upper() or None
        needs_buy, needs_sell = mode in ("rulo", "buy_usd"), mode in ("rulo", "sell_usd")
        if (needs_buy and not buy_via) or (needs_sell and not sell_via):
            radar = self.radar()
            if mode == "rulo" and radar["opportunities"]:
                best = radar["opportunities"][0]
                buy_via, sell_via = buy_via or best["buy_via"], sell_via or best["sell_via"]
            elif mode == "buy_usd":
                buy_via = (radar.get("cheapest_buy") or {}).get("id")
            elif mode == "sell_usd":
                sell_via = (radar.get("best_sell") or {}).get("id")
            if (needs_buy and not buy_via) or (needs_sell and not sell_via):
                raise EngineError("El radar todavía no tiene puertas con puntas de hoy.", 409)
        for via in (buy_via, sell_via):
            if via and via not in pairs:
                raise EngineError(f"{via} no está en el radar.", 404)
        if mode == "rulo" and buy_via == sell_via:
            raise EngineError("El rulo necesita dos instrumentos distintos.")

        balances, _, equity, mep_account = self.account()
        fee = self.fee_rate()
        legs = []
        if needs_buy:
            a = pairs[buy_via]
            legs += [("leg1", a["ars"], "buy", f"Comprás {a['ars']} en pesos"),
                     ("leg2", a["usd"], "sell", f"Lo vendés en dólares ({a['usd']})")]
        if needs_sell:
            b = pairs[sell_via]
            legs += [("leg3", b["usd"], "buy", f"Comprás {b['usd']} con dólares"),
                     ("leg4", b["ars"], "sell", f"Lo vendés en pesos ({b['ars']})")]
        books, infos, live = {}, {}, {}
        for role, symbol, side, _ in legs:
            books[role] = self.broker.depth(symbol, "T0")
            infos[role] = self.broker.asset(symbol)
            levels = books[role]["asks"] if side == "buy" else books[role]["bids"]
            live[role] = bool(levels) and self._symbol_today(symbol, books[role])
        symbols = {role: symbol for role, symbol, _, _ in legs}
        mep = (self._arb_cache or {}).get("mep_ref") or mep_account
        for ars_leg, usd_leg in (("leg1", "leg2"), ("leg4", "leg3")):
            if not mep and ars_leg in books:   # sin radar ni AL30D: el dólar del propio par
                mep = fx_rates(books[ars_leg], books[usd_leg], factor(symbols[ars_leg]), factor(symbols[usd_leg]))["mid"]
        if not mep:
            raise EngineError("Todavía no hay un dólar de referencia: escaneá el radar.", 409)

        def levels_of(role, side):
            return books[role]["asks"] if side == "buy" else books[role]["bids"]

        def band(role, side):
            """Hasta dónde barre la pata (0,25% desde la mejor punta) y cuánto hay en ese rango."""
            levels = levels_of(role, side)
            if not levels:
                return None, 0.0
            top = levels[0]["price"]
            edge = top * (1 + config.ARB_SLIPPAGE) if side == "buy" else top * (1 - config.ARB_SLIPPAGE)
            return edge, sweep(levels, None, edge, side == "buy")[1]

        def lots(qty, role):
            lot = infos[role]["lot_size"] or 1
            return max(0.0, math.floor(qty / lot + 1e-9) * lot)

        def estimate(role, side, qty, limit):
            gross = qty * limit / factor(symbols[role])
            try:
                est = self.broker.estimate(symbols[role], side, qty, limit, "T0")
                self._learn_fee(est)
                return est["fees"]
            except IOLApiError:
                return gross * fee

        checks, qty, limit, fees = [], {}, {}, {}
        capped = False
        if needs_buy:
            amount = float(body.get("amount_ars") or 0) or 0.10 * equity
            if amount > balances["ARS"]["t0"]:
                amount, capped = balances["ARS"]["t0"], True
            edge1, cap1 = band("leg1", "buy")
            edge2, cap2 = band("leg2", "sell")
            if edge1 and edge2:
                q1 = lots(amount / (edge1 / factor(symbols["leg1"]) * (1 + fee)), "leg1")
                room = lots(min(cap1, cap2), "leg1")
                if mode == "rulo":
                    edge3, cap3 = band("leg3", "buy")
                    edge4, cap4 = band("leg4", "sell")
                    if edge3 and edge4:
                        usd_room = min(cap3, cap4) * edge3 / factor(symbols["leg3"]) * (1 + fee)
                        room = min(room, lots(usd_room / (edge2 / factor(symbols["leg2"]) * (1 - fee)), "leg1"))
                if q1 > room:
                    q1, capped = room, True
                qty["leg1"] = qty["leg2"] = q1
                limit["leg1"] = sweep(levels_of("leg1", "buy"), q1, edge1, True)[0]
                limit["leg2"] = sweep(levels_of("leg2", "sell"), q1, edge2, False)[0]
        if needs_sell:
            edge3, cap3 = band("leg3", "buy")
            edge4, cap4 = band("leg4", "sell")
            if edge3 and edge4:
                if mode == "rulo":
                    if limit.get("leg2") and qty.get("leg2"):
                        fees["leg2"] = estimate("leg2", "sell", qty["leg2"], limit["leg2"])
                        usd = qty["leg2"] * limit["leg2"] / factor(symbols["leg2"]) - fees["leg2"]
                    else:
                        usd = 0.0
                else:
                    usd = float(body.get("amount_usd") or 0) or balances["USD"]["t0"]
                    if usd > balances["USD"]["t0"]:
                        usd, capped = balances["USD"]["t0"], True
                q3 = lots(usd / (edge3 / factor(symbols["leg3"]) * (1 + fee)), "leg3")
                room = lots(min(cap3, cap4), "leg3")
                if q3 > room:
                    q3, capped = room, True
                qty["leg3"] = qty["leg4"] = q3
                limit["leg3"] = sweep(levels_of("leg3", "buy"), q3, edge3, True)[0]
                limit["leg4"] = sweep(levels_of("leg4", "sell"), q3, edge4, False)[0]

        rows = []
        for role, symbol, side, reason in legs:
            q, px = qty.get(role, 0.0), limit.get(role)
            cur = self.currency(symbol)
            amount = round(q * px / factor(symbol), 2) if px else 0.0
            row = {"symbol": symbol, "side": side, "quantity": q, "limit_price": px or 0.0, "amount": amount,
                   "currency": cur, "amount_ars": round(amount * (mep if cur == "USD" else 1), 2),
                   "settlement_term": "T0", "since_event_pct": None, "day_change_pct": None, "status": "ok",
                   "reason": reason, "role": role}
            if not live[role]:
                row.update(status="blocked", reason="Sin puntas de hoy: no parece el simulador")
            elif not px:
                row.update(status="skipped", reason="No hay punta para esta pata")
            elif q < max(infos[role]["min_quantity"], infos[role]["lot_size"] or 1):
                row.update(status="skipped", quantity=0.0, amount=0.0, amount_ars=0.0,
                           reason="No alcanza para 1 unidad")
            rows.append(row)
        ready = all(r["status"] == "ok" for r in rows)

        plan = {"mode": mode, "buy_via": buy_via, "sell_via": sell_via, "mep_ref": mep, "fee_per_side": fee,
                "net_ars": None, "net_pct": None, "rate_buy": None, "rate_sell": None}
        if ready:
            for role, _, side, _ in legs:
                if role not in fees:
                    fees[role] = estimate(role, side, qty[role], limit[role])
            flows = {role: qty[role] * limit[role] / factor(symbols[role]) for role in qty}
            ars_out = flows.get("leg1", 0.0) + fees.get("leg1", 0.0)
            usd_in = flows.get("leg2", 0.0) - fees.get("leg2", 0.0)
            usd_out = flows.get("leg3", 0.0) + fees.get("leg3", 0.0)
            ars_in = flows.get("leg4", 0.0) - fees.get("leg4", 0.0)
            if mode == "rulo":
                net, spent = ars_in - ars_out + (usd_in - usd_out) * mep, ars_out
                plan.update(rate_buy=ars_out / usd_in, rate_sell=ars_in / usd_out)
            elif mode == "buy_usd":
                net, spent = usd_in * mep - ars_out, ars_out
                plan["rate_buy"] = ars_out / usd_in
            else:
                net, spent = ars_in - usd_out * mep, usd_out * mep
                plan["rate_sell"] = ars_in / usd_out
            plan.update(net_ars=net, net_pct=net / spent * 100 if spent else 0.0)
            pct = plan["net_pct"]
            if mode == "rulo":
                gross = (plan["rate_sell"] / plan["rate_buy"] - 1) * 100
                if pct >= config.ARB_MIN_NET_PCT:
                    checks.append({"level": "green", "title": "Ganancia estimada",
                                   "detail": f"ARS {money(net)} ({signed_pct(pct)}) después de las cuatro comisiones. "
                                             f"Comprás el dólar a {money(plan['rate_buy'])} y lo vendés a "
                                             f"{money(plan['rate_sell'])}."})
                else:
                    checks.append({"level": "red", "title": "Sin ganancia",
                                   "detail": f"Con comisiones, el dólar sale {money(plan['rate_buy'])} y se vende a "
                                             f"{money(plan['rate_sell'])} ({signed_pct(gross)}): el rulo "
                                             f"{'perdería' if net < 0 else 'ganaría apenas'} ARS {money(abs(net))}."})
                checks.append({"level": "yellow", "title": "Riesgo de patas",
                               "detail": f"Las órdenes van una por una. Si una no se ejecuta, queda {pairs[buy_via]['ars']} "
                                         f"o {pairs[sell_via]['ars']} en cartera: cerrá la jugada para venderlo en pesos."})
            else:
                rate = plan["rate_buy"] if mode == "buy_usd" else plan["rate_sell"]
                vs = (rate / mep - 1) * 100
                verb = "Pagás" if mode == "buy_usd" else "Te pagan"
                good = vs <= 0.5 if mode == "buy_usd" else vs >= -0.5
                checks.append({"level": "green" if good else "yellow", "title": "Dólar",
                               "detail": f"{verb} {money(rate)} por dólar, con comisiones ({signed_pct(vs)} vs el MEP "
                                         f"de referencia {money(mep)})."})
        else:
            checks.append({"level": "red", "title": "Falta una pata",
                           "detail": "Alguna pata no tiene puntas de hoy o no alcanza para 1 unidad."})
        if capped:
            checks.append({"level": "yellow", "title": "Monto topeado",
                           "detail": "Lo limitó el efectivo disponible o lo que hay en las puntas (barre hasta 0,25%)."})

        if mode == "rulo":
            title = f"Rulo {buy_via} → {sell_via}"
            warning = (f"Pesos → dólares por {buy_via} → pesos por {sell_via}. Cuatro órdenes límite, una por vez; "
                       f"cada una sale con lo que ejecutó la anterior.")
        elif mode == "buy_usd":
            title = f"Comprar dólares vía {buy_via}"
            warning = f"Comprás dólares MEP por {buy_via}, la puerta más barata del radar. Dos órdenes, una por vez."
        else:
            title = f"Vender dólares vía {sell_via}"
            warning = f"Vendés dólares MEP por {sell_via}, la puerta que mejor los paga. Dos órdenes, una por vez."
        budget = rows[0]["amount_ars"] if rows else 0.0
        result = self._store("fx", {"id": mode, "title": title}, rows, budget, checks, None, "", warning=warning)
        with self.lock:
            self.proposals[result["proposal_id"]]["fx"] = plan
        result["fx"] = {k: (round(v, 2) if isinstance(v, float) else v) for k, v in plan.items()}
        result["fx"]["fee_per_side"] = round(fee, 4)
        return result

    # ================================================================== ejecución
    def _execute_fx(self, proposal, run):
        plan = proposal["fx"]
        run["fx"] = {k: plan[k] for k in ("mode", "buy_via", "sell_via", "mep_ref")}
        rows = {r["role"]: r for r in proposal["orders"]}
        ops = self._safe_operations()
        prev = None
        for role in LEGS:
            row = rows.get(role)
            if not row:
                continue
            first = prev is None
            if first:
                qty = row["quantity"]
            elif role in ("leg2", "leg4"):
                qty = prev["filled_quantity"]   # vende exactamente lo que compró la pata anterior
                qty = self._settled_qty(run, row["symbol"], qty)
            else:
                self._wait_usd(run, prev)
                qty = self._fx_qty_from_usd(row, prev)
            if qty <= 0:
                run["notes"].append(f"No quedó cantidad para la pata de {row['symbol']}.")
                break
            prev = self._fx_leg(run, row, qty, 0.0 if first else config.ARB_EXIT_SLIPPAGE, ops)
            if prev["filled_quantity"] <= 0:
                break
        self._fx_notes(run)
        self._close_if_flat(run)
        self._log_run(run)
        return self._result(run)

    def _available(self, symbol):
        target = self.base(symbol)
        try:
            return sum(p["available"] for p in self.broker.positions() if self.base(p["symbol"] or "") == target)
        except IOLApiError:
            return 0.0

    def _settled_qty(self, run, symbol, qty):
        """Espera a que lo comprado figure disponible ("plata en mano") antes de venderlo. Si al
        vencer la espera hay menos, vende lo que haya."""
        started, deadline = time.time(), time.time() + config.ARB_SETTLE_WAIT_S
        available = self._available(symbol)
        while available + 1e-9 < qty and time.time() < deadline:
            time.sleep(config.ARB_SETTLE_POLL_S)
            available = self._available(symbol)
        waited = round(time.time() - started)
        if waited >= config.ARB_SETTLE_POLL_S:
            run["notes"].append(f"Esperé {waited} s a que {self.base(symbol)} quedara disponible para vender.")
        return min(qty, max(0.0, available))

    def _wait_usd(self, run, prev):
        """Antes de comprar con los dólares de la pata anterior, espera a que estén disponibles."""
        filled = prev["filled_quantity"]
        need = filled * (prev["avg_price"] or prev["limit_price"]) / factor(prev["symbol"]) * (1 - self.fee_rate())
        started, deadline = time.time(), time.time() + config.ARB_SETTLE_WAIT_S
        while time.time() < deadline:
            try:
                if self.broker.balances()["USD"]["t0"] + 1e-6 >= need:
                    break
            except IOLApiError:
                pass
            time.sleep(config.ARB_SETTLE_POLL_S)
        waited = round(time.time() - started)
        if waited >= config.ARB_SETTLE_POLL_S:
            run["notes"].append(f"Esperé {waited} s a que los dólares quedaran disponibles.")

    def _fx_qty_from_usd(self, row, prev):
        """Pata 3 del rulo: compra la especie D con los dólares que dejó la pata 2."""
        filled = prev["filled_quantity"]
        usd = filled * (prev["avg_price"] or prev["limit_price"]) / factor(prev["symbol"])
        usd -= prev["fees"] * filled / prev["quantity"] if prev.get("fees") and prev["quantity"] else usd * self.fee_rate()
        try:
            usd = min(usd, self.broker.balances()["USD"]["t0"])
            lot = self.broker.asset(row["symbol"])["lot_size"] or 1
        except IOLApiError:
            lot = 1
        unit = row["limit_price"] * (1 + config.ARB_EXIT_SLIPPAGE) / factor(row["symbol"]) * (1 + self.fee_rate())
        return max(0.0, math.floor(usd / unit / lot + 1e-9) * lot)

    def _fx_leg(self, run, row, qty, slip, ops):
        symbol, side = row["symbol"], row["side"]
        order = {"symbol": symbol, "side": side, "quantity": qty, "limit_price": row["limit_price"],
                 "settlement_term": "T0", "order_id": None, "status": "rejected", "filled_quantity": 0.0,
                 "avg_price": 0.0, "fees": 0.0, "stop": None, "take": None, "message": "", "role": row["role"],
                 "currency": row.get("currency") or self.currency(symbol)}
        with self.lock:
            run["orders"].append(order)
        try:
            book = self.broker.depth(symbol, "T0")
        except IOLApiError as exc:
            order["message"] = str(exc)
            return order
        levels = book["asks"] if side == "buy" else book["bids"]
        if not levels or not self._symbol_today(symbol, book):
            order["message"] = "Sin puntas de hoy: no se envió"
            return order
        ref = row["limit_price"]
        edge = ref * (1 + slip) if side == "buy" else ref * (1 - slip)
        price = sweep(levels, qty, edge, side == "buy")[0]
        if price is None:
            order["message"] = ("La punta se movió desde la propuesta: no se envió" if not slip else
                                f"El precio se alejó más de {money(slip * 100)}%: no se envió")
            return order
        order["limit_price"] = price
        if self._would_cross(ops, symbol, side, price):
            order["message"] = "Cruzaría con una orden propia: no se envió"
            return order
        self._send(order)
        if order["order_id"]:
            self._follow(run, seconds=min(self.follow_seconds, config.ARB_FOLLOW_S))
            self._cancel_leftovers(run)
        return order

    def _fx_notes(self, run):
        done = {}
        for order in run["orders"]:
            if order["role"] in LEGS and order["filled_quantity"] > 0:
                done[order["role"]] = order

        def implied(ars_order, usd_order):
            ars_px = (ars_order["avg_price"] or ars_order["limit_price"]) / factor(ars_order["symbol"])
            usd_px = (usd_order["avg_price"] or usd_order["limit_price"]) / factor(usd_order["symbol"])
            return ars_px / usd_px if usd_px else 0.0

        if "leg1" in done and "leg2" in done:
            run["notes"].append(f"Compraste dólares a {money(implied(done['leg1'], done['leg2']))} "
                                f"vía {run['fx']['buy_via']} (sin comisiones).")
        if "leg3" in done and "leg4" in done:
            run["notes"].append(f"Vendiste dólares a {money(implied(done['leg4'], done['leg3']))} "
                                f"vía {run['fx']['sell_via']} (sin comisiones).")
        if not done:
            run["notes"].append("La primera orden no se ejecutó: no se movió nada.")
        _, usd, _, _, _ = self._fx_flows(run)
        if run["fx"]["mode"] == "rulo" and usd > 0.01:
            run["notes"].append(f"Quedaron US$ {money(usd)} de vuelto: no alcanzaban para otra unidad.")
        for symbol, qty in self._run_positions(run).items():
            if qty > 1e-9:
                run["notes"].append(f"Quedó {qty:g} {symbol} en cartera: cerrá la jugada para venderlo en pesos.")

    def _fx_flows(self, run):
        """Plata que entró y salió en cada moneda, con comisiones, y el costo de la primera compra."""
        mep = (run.get("fx") or {}).get("mep_ref") or self._mep() or 0.0
        fee = self.fee_rate()
        ars = usd = spent = 0.0
        ars_px, usd_px = {}, {}
        for order in run["orders"]:
            filled = order["filled_quantity"]
            if filled <= 0:
                continue
            price = order["avg_price"] or order["limit_price"]
            gross = filled * price / factor(order["symbol"])
            cost = order["fees"] * filled / order["quantity"] if order.get("fees") and order["quantity"] else gross * fee
            flow = gross - cost if order["side"] == "sell" else -(gross + cost)
            in_usd = self.currency(order["symbol"]) == "USD"
            if in_usd:
                usd += flow
                usd_px[self.base(order["symbol"])] = price
            else:
                ars += flow
                ars_px[order["symbol"]] = price
            if order["side"] == "buy" and not spent:
                spent = (gross + cost) * (mep if in_usd else 1)
        return ars, usd, spent, ars_px, usd_px

    def _fx_pnl(self, run):
        """Ganancia en pesos: flujos en pesos, más los dólares netos al MEP de referencia, más lo
        que haya quedado en cartera a precio de salida."""
        mep = (run.get("fx") or {}).get("mep_ref") or self._mep() or 0.0
        fee = self.fee_rate()
        ars, usd, spent, ars_px, usd_px = self._fx_flows(run)
        open_value = 0.0
        for symbol, qty in self._run_positions(run).items():
            if qty <= 1e-9:
                continue
            price = (self.cache.get(symbol) or {}).get("last") or ars_px.get(symbol)
            if price:
                open_value += qty * price / factor(symbol) * (1 - fee)
            elif symbol in usd_px:
                open_value += qty * usd_px[symbol] / factor(symbol) * mep * (1 - fee)
        net = ars + usd * mep + open_value
        return round(net, 2), (round(net / spent * 100, 2) if spent else 0.0)
