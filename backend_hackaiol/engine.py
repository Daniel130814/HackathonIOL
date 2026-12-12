"""Motor de la terminal y del Modo Noticia.

Una jugada recorre cinco pasos:
1. Noticia: foto de precios en ese momento.
2. Propuesta: freno al FOMO, más peso a los rezagados y tamaño.
3. Ejecución: estimate, orden límite y seguimiento durante unos segundos.
4. Protecciones: el take profit queda como venta límite en el libro. El stop loss lo vigila el
   backend, porque la API no tiene stops.
5. Cierre con la ganancia neta de comisiones.

El radar de dólar implícito y los rulos viven en arbitraje.py (ArbitrageMixin).
"""
import json
import math
import threading
import time
import uuid
from datetime import date, datetime
from pathlib import Path

import config
from arbitraje import ArbitrageMixin
from iol_api import IOLApiError
from mercado import MarketMixin
from plata_quieta import IdleCashMixin

OPEN = ("sent", "pending", "partial")


class EngineError(Exception):
    def __init__(self, message, status=400):
        super().__init__(message)
        self.status = status


def _now():
    return datetime.now().isoformat(timespec="seconds")


def _pct(value):
    return f"{value:+.1f}%".replace(".", ",")


def factor(symbol):
    return config.BOND_PRICE_FACTOR if symbol in config.KNOWN_BONDS else 1


def safe_step(price):
    """Paso grueso a propósito, múltiplo de los ticks posibles de BYMA. Así no rebota por precio
    inválido una orden con precio calculado (un escalón o un take profit)."""
    if price < 100:
        return 0.1
    if price < 1000:
        return 1.0
    if price < 10000:
        return 5.0
    if price < 100000:
        return 100.0
    return 500.0


def round_down(price):
    step = safe_step(price)
    return round(math.floor(price / step) * step, 2)


def round_up(price):
    step = safe_step(price)
    return round(math.ceil(price / step) * step, 2)


class Engine(ArbitrageMixin, MarketMixin, IdleCashMixin):
    def __init__(self, broker, allow_orders=False, data_dir=None):
        self.broker = broker
        self.allow_orders = bool(allow_orders) or broker.mode == "mock"
        self.data_dir = Path(data_dir) if data_dir else config.DATA_DIR
        self.data_dir.mkdir(parents=True, exist_ok=True)
        self.lock = threading.RLock()
        self.plays = self._load_playbook()
        self.events, self.proposals, self.runs, self.protections = {}, {}, {}, {}
        self.cache = {}
        self.follow_seconds, self.follow_every = config.FOLLOW_SECONDS, config.FOLLOW_EVERY_S
        self.last_error = ""
        self._mock_start = None
        self._stop = threading.Event()
        self._arb_init()
        self._movers_init()

    # ================================================================== playbook y mercado
    def _load_playbook(self):
        path = self.data_dir / "playbook.json"
        if not path.exists():
            path = config.DATA_DIR / "playbook.json"
        plays = {}
        for play in json.loads(path.read_text(encoding="utf-8")):
            assets = play.get("assets") or []
            if assets and round(sum(a["weight"] for a in assets)) != 100:
                raise ValueError(f"{play['id']}: los pesos no suman 100")
            plays[play["id"]] = play
        return plays

    def playbook_public(self):
        return {"plays": [{"id": p["id"], "title": p["title"], "kind": p["kind"], "assets": p.get("assets") or []}
                          for p in self.plays.values()]}

    def play_symbols(self):
        symbols = []
        for play in self.plays.values():
            for asset in play.get("assets") or []:
                if asset["symbol"] not in symbols:
                    symbols.append(asset["symbol"])
        for symbol in ("AL30", "AL30D"):   # para valuar los dólares al MEP implícito
            if symbol not in symbols:
                symbols.append(symbol)
        return symbols

    def refresh_quote(self, symbol, term=None):
        quote = self.broker.quote(symbol, term)
        with self.lock:
            self.cache[symbol] = {"last": quote["last"], "day_change_pct": quote["day_change_pct"],
                                  "at": time.time(), "updated": quote["updated"]}
        return quote

    def prime(self):
        """Carga las cotizaciones del playbook y fija el patrimonio inicial del día."""
        for symbol in self.play_symbols():
            try:
                self.refresh_quote(symbol)
            except IOLApiError as exc:
                self.last_error = f"{symbol}: {exc}"
        try:
            self._day_start(self.account()[2])
        except IOLApiError as exc:
            self.last_error = f"Cuenta: {exc}"

    def _market(self, symbol, side):
        """Cotización y libro. Si en T0 no hay puntas del lado que hace falta, prueba T1."""
        term = config.SETTLEMENT
        quote = self.refresh_quote(symbol, term)
        book = self.broker.depth(symbol, term)
        note = ""
        if not (book["asks"] if side == "buy" else book["bids"]) and term == "T0":
            alt_quote, alt_book = self.broker.quote(symbol, "T1"), self.broker.depth(symbol, "T1")
            if alt_book["asks"] if side == "buy" else alt_book["bids"]:
                quote, book, term, note = alt_quote, alt_book, "T1", "T1: la plata vuelve mañana"
        return quote, book, term, note

    def _live(self, quote, book, side):
        """Candado del simulador. En modo api solo se opera con puntas de hoy. Hoy es sábado y el
        mercado real está cerrado, así que un libro activo con fecha de hoy es el simulador."""
        if self.broker.mode == "mock":
            return True
        levels = book["asks"] if side == "buy" else book["bids"]
        if not levels:
            return False
        if not config.DATE_GUARD:
            return True
        today = date.today()
        stamp = f"{book.get('updated', '')} {quote.get('updated', '')}"
        return today.isoformat() in stamp or today.strftime("%d/%m/%Y") in stamp

    @staticmethod
    def _buy_limit(book, last):
        """Precio real del libro, sin pagar más de 1,5% sobre el último."""
        cap = last * config.BUY_CAP
        levels = [lv for lv in book["asks"] if lv["price"] <= cap]
        return levels[-1]["price"] if levels else None

    @staticmethod
    def _sell_limit(book, last):
        floor = last * config.SELL_FLOOR
        levels = [lv for lv in book["bids"] if lv["price"] >= floor]
        return levels[-1]["price"] if levels else None

    @staticmethod
    def _depth_cap(levels, cap, buy=True):
        """Como máximo la mitad de lo visible dentro del tope, para no barrer el libro."""
        inside = [lv for lv in levels if (lv["price"] <= cap if buy else lv["price"] >= cap)]
        return math.floor(sum(lv["size"] for lv in inside) * 0.5)

    # ================================================================== cuenta
    def _mep(self):
        ars, usd = self.cache.get("AL30"), self.cache.get("AL30D")
        if ars and usd and usd["last"] > 0:
            return ars["last"] / usd["last"]
        radar = self._arb_cache   # sin AL30/AL30D, la mediana del radar
        return radar["mep_ref"] if radar and radar.get("mep_ref") else None

    def account(self):
        balances, positions = self.broker.balances(), self.broker.positions()
        mep = self._mep()
        for position in positions:
            if self.currency(position.get("symbol") or "") == "USD":
                self._value_in_pesos(position, mep)
        usd = balances["USD"]["total"]
        equity = sum(p["value_ars"] for p in positions) + balances["ARS"]["total"] + (usd * mep if mep else 0.0)
        return balances, positions, round(equity, 2), mep

    def _value_in_pesos(self, position, mep):
        """AL30C o AL30D vienen con precio en dólares. Para el simulador son instrumentos aparte, así
        que se valúan a su propio precio en dólares, pasado a pesos al MEP (igual que el costo)."""
        symbol, qty = position["symbol"], position["quantity"]
        per = factor(symbol)
        value = qty * position["price"] / per * (mep or 0.0)
        cost = qty * position["avg_price"] / per * (mep or 0.0)
        position.update(currency="USD", value_ars=round(value, 2), pnl_ars=round(value - cost, 2) if cost else 0.0)

    def _cost_price(self, symbol):
        """Precio promedio de compra de la tenencia, para medir el resultado de una venta manual."""
        target, qty, total = self.base(symbol), 0.0, 0.0
        for position in self.broker.positions():
            if self.base(position["symbol"] or "") == target and position["symbol"] == symbol and position["avg_price"]:
                qty += position["quantity"]
                total += position["quantity"] * position["avg_price"]
        return total / qty if qty else None

    def _day_start(self, equity):
        if self.broker.mode == "mock":
            if self._mock_start is None:
                self._mock_start = equity
            return self._mock_start
        path, today = self.data_dir / "day_start.json", date.today().isoformat()
        try:
            saved = json.loads(path.read_text(encoding="utf-8"))
            if saved.get("date") == today:
                return float(saved["equity_ars"])
        except (OSError, ValueError, KeyError):
            pass
        path.write_text(json.dumps({"date": today, "equity_ars": equity}), encoding="utf-8")
        return equity

    def _held(self, symbol):
        # AL30D se vende con la tenencia de AL30. Suma las dos por si IOL las lista por separado.
        target = self.base(symbol)
        return sum(p["quantity"] for p in self.broker.positions() if self.base(p["symbol"] or "") == target)

    def _safe_operations(self):
        try:
            return self.broker.operations()
        except IOLApiError as exc:
            self.last_error = f"Operaciones: {exc}"
            return []

    def _free_units(self, symbol, ops=None, keep=()):
        """Cancela las ventas propias pendientes del mismo título antes de vender. Si no, una venta
        vieja (por ejemplo, un take profit que quedó de antes de reiniciar) reserva los títulos y la
        venta nueva rebota."""
        target, freed = self.base(symbol), 0
        for op in ops if ops is not None else self._safe_operations():
            if op["side"] == "sell" and op["status"] in ("pending", "partial") and op["order_id"] not in keep \
                    and self.base(op["symbol"] or "") == target:
                try:
                    self.broker.cancel_order(op["order_id"])
                    freed += 1
                except IOLApiError:
                    pass
        return freed

    @staticmethod
    def _would_cross(ops, symbol, side, price):
        for op in ops:
            if op["symbol"] != symbol or op["status"] not in ("pending", "partial"):
                continue
            if side == "buy" and op["side"] == "sell" and price >= op["limit_price"]:
                return True
            if side == "sell" and op["side"] == "buy" and price <= op["limit_price"]:
                return True
        return False

    # ================================================================== noticia y propuesta
    def new_event(self, body):
        headline = str(body.get("headline") or "").strip()[:140]
        missing = [s for s in self.play_symbols()
                   if s not in self.cache or time.time() - self.cache[s]["at"] > 120]
        for symbol in missing:
            try:
                self.refresh_quote(symbol)
            except IOLApiError:
                pass
        with self.lock:
            snapshot = {s: {"last": c["last"], "bid": None, "ask": None, "day_change_pct": round(c["day_change_pct"], 2)}
                        for s, c in self.cache.items()}
            event = {"event_id": "ev-" + uuid.uuid4().hex[:8], "headline": headline, "created_at": _now(),
                     "snapshot": snapshot}
            self.events[event["event_id"]] = event
        return event

    def propose(self, body):
        play_id = str(body.get("play_id") or "")
        if play_id == "manual":
            return self._propose_manual(body)
        if play_id == "sell_all":
            return self._propose_sell_all(body)
        play = self.plays.get(play_id)
        if not play:
            raise EngineError("Jugada desconocida.", 404)
        size = int(body.get("size_pct") or 20)
        if size not in (10, 20, 30):
            raise EngineError("El tamaño tiene que ser 10, 20 o 30%.")
        event = self.events.get(str(body.get("event_id") or ""))
        headline = str(body.get("headline") or (event or {}).get("headline") or "")[:140]
        balances, positions, equity, _ = self.account()
        if play["kind"] == "protect":
            return self._propose_protect(play, positions)
        room = max(0.0, config.MAX_EXPOSURE * equity - self._open_exposure())
        budget = min(size / 100 * equity, balances["ARS"]["t0"], room)
        checks = []
        if budget < size / 100 * equity - 1:
            reason = "el efectivo disponible" if balances["ARS"]["t0"] <= room else "el tope de 75% en jugadas abiertas"
            checks.append({"level": "yellow", "title": "Presupuesto topeado",
                           "detail": f"El monto quedó limitado por {reason}."})
        if play["kind"] == "ladder":
            budget = min(budget, config.LADDER_MAX_SHARE * equity)
            rows = self._ladder_rows(play, budget)
            return self._store("ladder", play, rows, budget, checks, event, headline,
                               warning="Compras escalonadas abajo: si alguien vende en pánico, compramos barato "
                                       "y salimos con +3%. Se cancelan a los 15 minutos.")
        close_runs = [r["run_id"] for r in self.runs.values() if r["status"] == "open" and r["kind"] != "protect"] \
            if play["kind"] == "exit_refuge" else []
        rows = self._buy_rows(play["assets"], event)
        self._size(rows, budget)
        total = sum(r["amount_ars"] for r in rows)
        for row in rows:
            if total and row["amount_ars"] > 0.4 * total and len([r for r in rows if r["amount_ars"]]) > 1:
                checks.append({"level": "yellow", "title": "Concentración",
                               "detail": f"{row['symbol']} se lleva más del 40% de la jugada."})
        max_loss = total * 0.03
        checks.append({"level": "green", "title": "Pérdida máxima con el stop",
                       "detail": f"Cerca de ARS {max_loss:,.0f} si salta el stop de −3%.".replace(",", ".")})
        if close_runs:
            checks.append({"level": "yellow", "title": "Cierra lo abierto",
                           "detail": f"Antes de comprar refugio se cierran {len(close_runs)} jugadas abiertas."})
        if play.get("fx_hint"):
            hint = self._fx_hint()
            if hint:
                checks.append(hint)
        return self._store(play["kind"], play, rows, budget, checks, event, headline,
                           warning=self._warning(rows), close_runs=close_runs)

    def _buy_rows(self, assets, event):
        rows = []
        for asset in assets:
            symbol = asset["symbol"]
            row = {"symbol": symbol, "side": "buy", "weight": asset["weight"], "quantity": 0, "limit_price": 0.0,
                   "amount_ars": 0.0, "settlement_term": config.SETTLEMENT, "since_event_pct": None,
                   "day_change_pct": 0.0, "status": "ok", "reason": "", "role": "entry", "lot": 1, "min_qty": 1,
                   "max_qty": 0}
            rows.append(row)
            try:
                quote, book, term, note = self._market(symbol, "buy")
                info = self.broker.asset(symbol)
            except IOLApiError as exc:
                row.update(status="blocked", reason=str(exc))
                continue
            last = quote["last"]
            row.update(last=last, day_change_pct=round(quote["day_change_pct"], 2), settlement_term=term,
                       reason=note, lot=info["lot_size"], min_qty=info["min_quantity"],
                       max_qty=self._depth_cap(book["asks"], last * config.BUY_CAP))
            snap = ((event or {}).get("snapshot") or {}).get(symbol)
            if snap and snap.get("last"):
                row["since_event_pct"] = round((last / snap["last"] - 1) * 100, 2)
            limit = self._buy_limit(book, last)
            if not self._live(quote, book, "buy"):
                row.update(status="blocked", reason="Sin puntas de hoy: no parece el simulador")
            elif row["since_event_pct"] is not None and row["since_event_pct"] >= config.LATE_SINCE_EVENT_PCT:
                row.update(status="late", reason=f"Llegaste tarde: ya subió {_pct(row['since_event_pct'])} desde la noticia")
            elif row["day_change_pct"] >= config.LATE_DAY_PCT:
                row.update(status="late", reason=f"Llegaste tarde: ya sube {_pct(row['day_change_pct'])} en el día")
            elif limit is None:
                row.update(status="skipped", reason="La punta vendedora está más de 1,5% arriba del último")
            else:
                row["limit_price"] = limit
        return rows

    def _size(self, rows, budget):
        """Reparte el presupuesto. La vuelta de rosca: más peso a los rezagados del sector."""
        ok = [r for r in rows if r["status"] == "ok"]
        if ok:
            moves = {r["symbol"]: r["since_event_pct"] if r["since_event_pct"] is not None else r["day_change_pct"]
                     for r in ok}
            top = max(moves.values())
            for row in ok:
                # Hasta el doble de peso para el que quedó 2 puntos o más atrás del que más se movió.
                row["tilt"] = 1 + min(1.0, max(0.0, top - moves[row["symbol"]]) / 2)
                if row["tilt"] >= 1.1 and not row["reason"]:
                    row["reason"] = f"Rezagado: +{round((row['tilt'] - 1) * 100)}% de peso"
            total = sum(r["weight"] * r["tilt"] for r in ok)
            for row in ok:
                row["unit_cost"] = row["limit_price"] / factor(row["symbol"]) * (1 + config.FEE_PER_SIDE)
                target = budget * row["weight"] * row["tilt"] / total
                qty = math.floor(target / row["unit_cost"] / row["lot"]) * row["lot"]
                if row["max_qty"] and qty > row["max_qty"]:
                    qty = math.floor(row["max_qty"] / row["lot"]) * row["lot"]
                    row["reason"] = "Achicado: puntas finas"
                row["quantity"] = qty
                if qty < row["min_qty"]:
                    row.update(quantity=0, status="skipped", reason="No alcanza para 1 unidad")
            valid = sorted([r for r in ok if r["status"] == "ok"], key=lambda r: r["unit_cost"])
            left = budget - sum(r["quantity"] * r["unit_cost"] for r in valid)
            changed = True
            while changed and valid:   # el sobrante va de a un lote, empezando por el más barato
                changed = False
                for row in valid:
                    step = row["unit_cost"] * row["lot"]
                    if step <= left and (not row["max_qty"] or row["quantity"] + row["lot"] <= row["max_qty"]):
                        row["quantity"] += row["lot"]
                        left -= step
                        changed = True
        for row in rows:
            row["amount_ars"] = round(row["quantity"] * row["limit_price"] / factor(row["symbol"]), 2)

    def _ladder_rows(self, play, budget):
        with self.lock:
            guarded = {p["symbol"] for p in self.protections.values() if p["active"] and p["type"] == "stop_loss"}
        rows, rungs = [], play.get("rungs_pct") or [-2.5, -4.5]
        for asset in play["assets"]:
            symbol = asset["symbol"]
            base = {"symbol": symbol, "side": "buy", "quantity": 0, "limit_price": 0.0, "amount_ars": 0.0,
                    "settlement_term": config.SETTLEMENT, "since_event_pct": None, "day_change_pct": 0.0,
                    "status": "ok", "reason": "", "role": "rung"}
            if symbol in guarded:
                # Evita que un stop propio le venda a una compra propia.
                rows.append({**base, "status": "skipped", "reason": "Ya tiene una jugada con stop: no se arma"})
                continue
            try:
                quote, book, term, _ = self._market(symbol, "buy")
                info = self.broker.asset(symbol)
            except IOLApiError as exc:
                rows.append({**base, "status": "blocked", "reason": str(exc)})
                continue
            live = self._live(quote, book, "buy")
            amount = budget * asset["weight"] / 100 / len(rungs)
            for pct in rungs:
                price = round_down(quote["last"] * (1 + pct / 100))
                unit = price / factor(symbol) * (1 + config.FEE_PER_SIDE)
                qty = math.floor(amount / unit / info["lot_size"]) * info["lot_size"]
                row = {**base, "quantity": qty, "limit_price": price, "settlement_term": term,
                       "day_change_pct": round(quote["day_change_pct"], 2),
                       "amount_ars": round(qty * price / factor(symbol), 2), "reason": f"Escalón {_pct(pct)}"}
                if not live:
                    row.update(status="blocked", reason="Sin puntas de hoy: no parece el simulador")
                elif qty < info["min_quantity"]:
                    row.update(status="skipped", quantity=0, amount_ars=0.0, reason="No alcanza para 1 unidad")
                rows.append(row)
        return rows

    def _propose_protect(self, play, positions):
        stop_pct = float(play.get("stop_pct", 3.0))
        with self.lock:
            covered = {p["symbol"] for p in self.protections.values() if p["active"] and p["type"] == "stop_loss"}
        rows, items = [], []
        for position in positions:
            symbol = position["symbol"]
            if symbol in covered or position["quantity"] <= 0:
                continue
            try:
                last = self.refresh_quote(symbol)["last"]
            except IOLApiError:
                continue
            trigger = round_down(last * (1 - stop_pct / 100))
            items.append({"symbol": symbol, "quantity": position["quantity"], "trigger_price": trigger})
            rows.append({"symbol": symbol, "side": "stop", "quantity": position["quantity"], "limit_price": trigger,
                         "amount_ars": 0.0, "settlement_term": "", "since_event_pct": None, "day_change_pct": 0.0,
                         "status": "ok", "reason": f"Stop −{stop_pct:g}%, vigilado por el backend", "role": "stop"})
        return self._store("protect", play, rows, 0.0, [], None, "", protect=items,
                           warning="Pone un stop a cada tenencia sin protección. No compra nada.")

    def _propose_sell_all(self, body):
        """Botón de pánico: una venta por cada tenencia, al precio del libro y nunca más de 1,5% abajo del
        último. Lo que está en dólares (AL30C, especies D) solo se vende si se pide."""
        include_usd = body.get("include_usd") is True
        mep = self._mep() or 0.0
        rows, skipped_usd = [], []
        for position in sorted(self.broker.positions(), key=lambda p: p.get("symbol") or ""):
            symbol, held = position.get("symbol") or "", float(position.get("quantity") or 0)
            if not symbol or held <= 0:
                continue
            currency = self.currency(symbol)
            row = {"symbol": symbol, "side": "sell", "quantity": held, "limit_price": 0.0, "amount_ars": 0.0,
                   "amount": 0.0, "currency": currency, "settlement_term": config.SETTLEMENT, "since_event_pct": None,
                   "day_change_pct": 0.0, "status": "ok", "reason": "", "role": "exit",
                   "cost_price": self._cost_price(symbol)}
            rows.append(row)
            if currency == "USD" and not include_usd:
                skipped_usd.append(symbol)
                row.update(status="skipped", reason="Está en dólares: tildá «con dólares» para venderla")
                continue
            try:
                quote, book, term, note = self._market(symbol, "sell")
            except IOLApiError as exc:
                row.update(status="skipped", reason=f"Sin precio: {exc}")
                continue
            limit = self._sell_limit(book, quote["last"])
            row.update(settlement_term=term, day_change_pct=round(quote["day_change_pct"], 2), reason=note)
            if not self._live(quote, book, "sell"):
                row.update(status="blocked", reason="Sin puntas de hoy: no parece el simulador")
            elif not limit:
                row.update(status="skipped", reason="No hay compradores hasta 1,5% abajo: vendela a mano con límite")
            else:
                row["limit_price"] = limit
            row["amount"] = round(held * (limit or quote["last"]) / factor(symbol), 2)
            row["amount_ars"] = round(row["amount"] * (mep if currency == "USD" else 1.0), 2)
        total = sum(r["amount_ars"] for r in rows if r["status"] == "ok")
        checks = [{"level": "green", "title": "Cobrás",
                   "detail": f"Cerca de ARS {total:,.0f} antes de comisiones (0,5% por venta).".replace(",", ".")}]
        if skipped_usd:
            checks.append({"level": "yellow", "title": "Dólares afuera",
                           "detail": f"{', '.join(skipped_usd)} no se vende: ya es dólar. Tildá «con dólares» "
                                     "si la querés vender también."})
        others = [r["symbol"] for r in rows if r["status"] != "ok" and r["symbol"] not in skipped_usd]
        if others:
            checks.append({"level": "yellow", "title": "Quedan sin vender",
                           "detail": f"{', '.join(others)}: el motivo está en cada fila."})
        buys = [op for op in self._safe_operations() if op["side"] == "buy" and op["status"] in ("pending", "partial")]
        if buys:
            checks.append({"level": "yellow", "title": "Compras abiertas",
                           "detail": f"Tenés {len(buys)} compras esperando en el libro: no se tocan. "
                                     "Si querés quedarte afuera, cancelalas en Órdenes abiertas."})
        play = {"id": "sell_all", "title": "Vender todo"}
        return self._store("sell_all", play, rows, total, checks, None, str(body.get("headline") or ""),
                           warning="Vende cada tenencia al precio del libro, hasta 1,5% abajo del último, y le saca "
                                   "el stop y el take. Lo que no se vende en 10 segundos se cancela y, si tenía "
                                   "stop, lo recupera.")

    def _propose_manual(self, body):
        symbol = str(body.get("symbol") or "").strip().upper()
        side = str(body.get("side") or "buy").lower()
        if not symbol:
            raise EngineError("Falta el símbolo.")
        if side not in ("buy", "sell"):
            raise EngineError("El lado tiene que ser buy o sell.")
        balances, _, _, mep = self.account()
        currency = self.currency(symbol)
        quote, book, term, note = self._market(symbol, side)
        info, last = self.broker.asset(symbol), quote["last"]
        limit = body.get("limit_price")
        limit = float(limit) if limit not in (None, "") else (
            self._buy_limit(book, last) if side == "buy" else self._sell_limit(book, last))
        row = {"symbol": symbol, "side": side, "quantity": 0, "limit_price": limit or 0.0, "amount_ars": 0.0,
               "amount": 0.0, "currency": currency, "settlement_term": term, "since_event_pct": None,
               "day_change_pct": round(quote["day_change_pct"], 2), "status": "ok", "reason": note, "role": "manual"}
        checks = []
        if not limit or limit <= 0:
            row.update(status="skipped", reason="No hay punta dentro de ±1,5% del último: poné un límite a mano")
        else:
            if body.get("quantity") not in (None, ""):
                qty = float(body["quantity"])
            else:
                amount = float(body.get("amount") or body.get("amount_ars") or 0)   # en la moneda del activo
                unit = limit / factor(symbol) * (1 + config.FEE_PER_SIDE)
                qty = math.floor(amount / unit / info["lot_size"]) * info["lot_size"]
            if side == "sell":
                held = self._held(symbol)
                if held <= 0:
                    owned = [p["symbol"] for p in self.broker.positions()
                             if p["symbol"] in self.sibling_species(symbol) and p["quantity"] > 0]
                    if owned:
                        raise EngineError(f"No tenés {symbol}: tenés {', '.join(owned)}. En el simulador cada especie "
                                          f"es un instrumento aparte, así que vendé {owned[0]}.")
                    raise EngineError(f"No tenés {symbol} en cartera.")
                qty = min(qty or held, held)
                row["cost_price"] = self._cost_price(symbol)
            row["quantity"] = qty
            row["amount"] = round(qty * limit / factor(symbol), 2)
            row["amount_ars"] = round(row["amount"] * ((mep or 0.0) if currency == "USD" else 1), 2)
            if qty < info["min_quantity"]:
                row.update(status="skipped", reason="La cantidad no llega al mínimo")
            elif side == "buy" and row["amount"] * (1 + config.FEE_PER_SIDE) > balances[currency]["t0"]:
                row.update(status="skipped", reason="Efectivo insuficiente" if currency == "ARS" else
                           "Dólares insuficientes")
            if side == "buy" and row["day_change_pct"] >= config.LATE_DAY_PCT:
                checks.append({"level": "yellow", "title": "FOMO",
                               "detail": f"Llegaste tarde: ya sube {_pct(row['day_change_pct'])} en el día."})
            if side == "buy" and limit > last * 1.05:
                checks.append({"level": "yellow", "title": "Límite alto",
                               "detail": "El límite está más de 5% arriba del último precio."})
        if not self._live(quote, book, side):
            row.update(status="blocked", reason="Sin puntas de hoy: no parece el simulador")
        play = {"id": "manual", "title": f"Orden manual {symbol}"}
        return self._store("manual", play, [row], row["amount_ars"], checks, None, str(body.get("headline") or ""),
                           warning="Orden manual: pasa por los mismos controles que las jugadas.")

    def _warning(self, rows):
        late = [r["symbol"] for r in rows if r["status"] == "late"]
        laggards = [r["symbol"] for r in rows if r["status"] == "ok" and r.get("tilt", 1) >= 1.1]
        parts = []
        if late:
            parts.append(f"{', '.join(late)} ya se movió: no lo perseguimos.")
        if laggards:
            parts.append(f"Más peso a los rezagados: {', '.join(laggards)}.")
        parts.append("Las comisiones de ida y vuelta rondan el 1,5%: cerrar por menos es perder.")
        return " ".join(parts)

    def _store(self, kind, play, rows, budget, checks, event, headline, warning="", close_runs=None, protect=None):
        if not self.allow_orders:
            checks.append({"level": "red", "title": "Órdenes desactivadas",
                           "detail": "Habilitalas con IOL_ALLOW_ORDERS=1 cuando la organización confirme el simulador."})
        has_work = any(r["status"] == "ok" and r["quantity"] > 0 for r in rows) or bool(close_runs)
        proposal = {"proposal_id": "pr-" + uuid.uuid4().hex[:10], "kind": kind, "play_id": play["id"],
                    "title": play["title"], "event_id": (event or {}).get("event_id"), "headline": headline,
                    "orders": rows, "close_runs": close_runs or [], "protect": protect or [],
                    "budget_ars": round(budget, 2), "checks": checks, "warning": warning,
                    "play": play, "expires_at": time.time() + config.PROPOSAL_TTL_S, "result": None,
                    "can_execute": self.allow_orders and has_work and not any(c["level"] == "red" for c in checks)}
        with self.lock:
            for pid in [p for p, v in self.proposals.items() if time.time() - v["expires_at"] > 600]:
                del self.proposals[pid]
            self.proposals[proposal["proposal_id"]] = proposal
        keys = ("symbol", "side", "quantity", "limit_price", "amount_ars", "settlement_term", "since_event_pct",
                "day_change_pct", "status", "reason", "role")
        orders = [{**{k: r.get(k) for k in keys}, "currency": r.get("currency") or self.currency(r["symbol"]),
                   "amount": r.get("amount", r.get("amount_ars"))} for r in rows]
        return {"proposal_id": proposal["proposal_id"], "expires_in_s": config.PROPOSAL_TTL_S,
                "play": {"id": play["id"], "title": play["title"]},
                "orders": orders, "close_runs": proposal["close_runs"],
                "warning": warning, "checks": checks, "budget_ars": proposal["budget_ars"],
                "breakeven_pct": round(config.FEE_PER_SIDE * 200, 1), "can_execute": proposal["can_execute"]}

    # ================================================================== ejecución
    def execute(self, body):
        with self.lock:
            proposal = self.proposals.get(str(body.get("proposal_id") or ""))
            if not proposal:
                raise EngineError("Esa propuesta no existe.", 404)
            if proposal["result"] is not None:
                return proposal["result"]   # doble toque: devuelve lo mismo y no manda nada
            if time.time() > proposal["expires_at"]:
                raise EngineError("La propuesta venció: pedí una nueva.", 409)
            if body.get("acknowledged") is not True:
                raise EngineError("Falta confirmar que leíste el análisis.")
            if not self.allow_orders:
                raise EngineError("El envío de órdenes está desactivado (IOL_ALLOW_ORDERS=1).", 403)
            if not proposal["can_execute"]:
                raise EngineError("Esta propuesta no tiene nada para ejecutar.", 409)
            stop_pct, take_pct = float(body.get("stop_pct", 3.0)), float(body.get("take_pct", 5.0))
            if not (0.5 <= stop_pct <= 20 and 0.5 <= take_pct <= 50):
                raise EngineError("Stop o take fuera de rango.")
            proposal["result"] = {"status": "executing"}
        try:
            result = self._execute(proposal, stop_pct, take_pct)
        except Exception:
            with self.lock:
                proposal["result"] = None
            raise
        with self.lock:
            proposal["result"] = result
        return result

    def _new_run(self, proposal, stop_pct, take_pct):
        play = proposal["play"]
        if proposal["kind"] == "ladder":
            stop_pct, take_pct = float(play.get("stop_pct", 3.0)), float(play.get("take_pct", 3.0))
        run = {"run_id": "run-" + uuid.uuid4().hex[:8], "play_id": proposal["play_id"],
               "play_title": proposal["title"], "kind": proposal["kind"], "headline": proposal["headline"],
               "status": "open", "created_at": _now(), "created_ts": time.time(), "orders": [],
               "stop_pct": stop_pct, "take_pct": take_pct, "notes": []}
        with self.lock:
            self.runs[run["run_id"]] = run
        return run

    def _execute(self, proposal, stop_pct, take_pct):
        run = self._new_run(proposal, stop_pct, take_pct)
        if proposal["kind"] == "fx":
            return self._execute_fx(proposal, run)
        if proposal["kind"] == "protect":
            for item in proposal["protect"]:
                self._add_protection(run, "stop_loss", item["symbol"], item["quantity"], item["trigger_price"])
            run["status"] = "protect"
            run["notes"].append(f"{len(proposal['protect'])} stops activos")
            self._log_run(run)
            return self._result(run)
        for run_id in proposal["close_runs"]:
            try:
                self.close_run({"run_id": run_id})
            except (EngineError, IOLApiError) as exc:
                run["notes"].append(f"No se pudo cerrar {run_id}: {exc}")
        ops = self._safe_operations()
        removed = []
        for row in proposal["orders"]:
            if row["status"] != "ok" or row["quantity"] <= 0:
                continue
            order = {"symbol": row["symbol"], "side": row["side"], "quantity": row["quantity"],
                     "limit_price": row["limit_price"], "settlement_term": row["settlement_term"], "order_id": None,
                     "status": "rejected", "filled_quantity": 0.0, "avg_price": 0.0, "fees": 0.0, "stop": None,
                     "take": None, "message": "", "role": row.get("role", "entry"), "cost_price": row.get("cost_price")}
            with self.lock:
                run["orders"].append(order)
            if row["side"] == "sell":
                # Libera los títulos que reserva el take profit y apaga el stop antes de vender.
                removed += self._unprotect(row["symbol"])
                self._free_units(row["symbol"])
            if self._would_cross(ops, row["symbol"], row["side"], row["limit_price"]):
                order["message"] = "Cruzaría con una orden propia: no se envió"
                continue
            self._send(order)
        if proposal["kind"] == "ladder":
            run["ladder_expires"] = time.time() + config.LADDER_TTL_S
        else:
            self._follow(run)
            self._cancel_leftovers(run)
            for order in run["orders"]:
                if order["side"] == "buy" and order["filled_quantity"] > 0:
                    self._protect(run, order)
            if removed:
                self._reprotect(run, removed)
        self._close_if_flat(run)
        if proposal["kind"] == "sell_all":
            self._close_sold_runs(run)
        self._log_run(run)
        return self._result(run)

    def _send(self, order):
        try:
            estimate = self.broker.estimate(order["symbol"], order["side"], order["quantity"], order["limit_price"],
                                            order["settlement_term"])
            expected = order["quantity"] * order["limit_price"] / factor(order["symbol"])
            if expected > 0 and estimate["amount"] > 0 and abs(estimate["amount"] - expected) / expected > 0.25:
                order["message"] = "El monto de IOL no coincide con el cálculo (unidad de precio): no se envió"
                return
            order["fees"] = estimate["fees"]
            self._learn_fee(estimate)
            order["order_id"] = self.broker.place_order(order["symbol"], order["side"], order["quantity"],
                                                        order["limit_price"], order["settlement_term"])
            order["status"], order["sent_ts"] = "sent", time.time()
        except IOLApiError as exc:
            order["message"] = str(exc)

    def _apply_ops(self, run, ops):
        by_id = {op["order_id"]: op for op in ops}
        with self.lock:
            for order in run["orders"]:
                live = by_id.get(order["order_id"])
                if live:
                    order["status"] = live["status"]
                    order["filled_quantity"] = live["filled_quantity"]
                    order["avg_price"] = live["avg_price"] or order["avg_price"]

    def _follow(self, run, seconds=None):
        deadline = time.time() + (self.follow_seconds if seconds is None else seconds)
        while True:
            self._apply_ops(run, self._safe_operations())
            pending = [o for o in run["orders"] if o["order_id"] and o["status"] in OPEN]
            if not pending or time.time() >= deadline:
                return
            time.sleep(self.follow_every)

    def _cancel_leftovers(self, run):
        """Lo ejecutado se queda; lo que no se ejecutó se cancela para liberar el efectivo."""
        for order in run["orders"]:
            if order["order_id"] and order["status"] in OPEN and order["role"] not in ("take", "rung"):
                try:
                    self.broker.cancel_order(order["order_id"])
                    order["status"] = "partial" if order["filled_quantity"] else "cancelled"
                    order["message"] = order["message"] or "No se ejecutó a tiempo: cancelada"
                except IOLApiError as exc:
                    order["message"] = f"No se pudo cancelar: {exc}"

    # ================================================================== protecciones
    def _add_protection(self, run, kind, symbol, quantity, trigger, order_id=None):
        protection = {"id": "pt-" + uuid.uuid4().hex[:8], "run_id": run["run_id"], "symbol": symbol, "type": kind,
                      "trigger_price": trigger, "quantity": quantity, "order_id": order_id, "active": True,
                      "created_at": _now()}
        with self.lock:
            self.protections[protection["id"]] = protection
        return protection

    def _protect(self, run, order):
        symbol, qty = order["symbol"], order["filled_quantity"]
        price = order["avg_price"] or order["limit_price"]
        self._add_protection(run, "stop_loss", symbol, qty, round_down(price * (1 - run["stop_pct"] / 100)))
        order["stop"] = "ok"
        take = round_up(price * (1 + run["take_pct"] / 100))
        try:
            order_id = self.broker.place_order(symbol, "sell", qty, take, order["settlement_term"])
            self._add_protection(run, "take_profit", symbol, qty, take, order_id)
            order["take"] = "ok"
        except IOLApiError as exc:
            order["take"] = "unavailable"
            order["message"] = f"Take profit no disponible ({exc}): usá Cerrar y asegurar ganancia"

    def _cancel_takes(self, symbol=None, run_id=None):
        with self.lock:
            takes = [p for p in self.protections.values() if p["active"] and p["type"] == "take_profit"
                     and (symbol is None or self.base(p["symbol"]) == self.base(symbol))
                     and (run_id is None or p["run_id"] == run_id)]
        for protection in takes:
            try:
                self.broker.cancel_order(protection["order_id"])
            except IOLApiError:
                pass   # si ya se ejecutó o se canceló, no hay nada que liberar
            protection["active"] = False
        return takes

    def _unprotect(self, symbol):
        removed = self._cancel_takes(symbol=symbol)
        with self.lock:
            for protection in self.protections.values():
                if protection["active"] and self.base(protection["symbol"]) == self.base(symbol):
                    protection["active"] = False
                    removed.append(protection)
        return removed

    def _reprotect(self, run, removed):
        """Después de una venta parcial, vuelve a proteger lo que queda con los mismos disparos."""
        done = set()
        for protection in removed:
            symbol = protection["symbol"]
            remaining = self._held(symbol)
            key = (symbol, protection["type"])
            if remaining <= 0 or key in done:
                continue
            done.add(key)
            origin = self.runs.get(protection["run_id"]) or run
            qty = min(protection["quantity"], remaining)   # nunca protege más de lo que estaba protegido
            if protection["type"] == "stop_loss":
                self._add_protection(origin, "stop_loss", symbol, qty, protection["trigger_price"])
            else:
                try:
                    order_id = self.broker.place_order(symbol, "sell", qty, protection["trigger_price"],
                                                       config.SETTLEMENT)
                    self._add_protection(origin, "take_profit", symbol, qty, protection["trigger_price"], order_id)
                except IOLApiError as exc:
                    run["notes"].append(f"No se pudo reponer el take profit de {symbol}: {exc}")

    def check_stops(self, symbol):
        last = (self.cache.get(symbol) or {}).get("last")
        if not last:
            return []
        with self.lock:
            hits = [p for p in self.protections.values() if p["active"] and p["type"] == "stop_loss"
                    and p["symbol"] == symbol and last <= p["trigger_price"]]
        return [self._fire_stop(p) for p in hits]

    def _fire_stop(self, protection):
        with self.lock:
            if not protection["active"]:
                return None
            protection["active"] = False
            run = self.runs.get(protection["run_id"])
        symbol = protection["symbol"]
        self._cancel_takes(symbol=symbol, run_id=protection["run_id"])
        ops = self._safe_operations()
        for op in ops:   # compras propias pendientes del mismo activo: fuera, para no cruzarse
            if op["symbol"] == symbol and op["side"] == "buy" and op["status"] in ("pending", "partial"):
                try:
                    self.broker.cancel_order(op["order_id"])
                except IOLApiError:
                    pass
        self._free_units(symbol, ops)
        quote, book, term, _ = self._market(symbol, "sell")
        limit = self._sell_limit(book, quote["last"]) or round_down(quote["last"] * config.SELL_FLOOR)
        qty = min(protection["quantity"], self._held(symbol))
        order = {"symbol": symbol, "side": "sell", "quantity": qty, "limit_price": limit, "settlement_term": term,
                 "order_id": None, "status": "rejected", "filled_quantity": 0.0, "avg_price": 0.0, "fees": 0.0,
                 "stop": None, "take": None, "message": "Stop loss", "role": "stop"}
        if qty > 0:
            self._send(order)
            self._apply_ops({"orders": [order]}, self._safe_operations())
        if run:
            with self.lock:
                run["orders"].append(order)
                run["notes"].append(f"Saltó el stop de {symbol}")
        return order

    def _reprice_exits(self, run):
        """Una venta de salida (stop o cierre) que no se ejecutó en 30 s se vuelve a mandar una vez,
        al precio de ese momento. Si el precio sigue cayendo, una salida colgada es el peor caso."""
        for order in list(run["orders"]):
            if order["role"] not in ("stop", "close") or order["status"] not in OPEN or not order["order_id"]:
                continue
            if order.get("repriced") or time.time() - order.get("sent_ts", time.time()) < 30:
                continue
            order["repriced"] = True
            try:
                self.broker.cancel_order(order["order_id"])
            except IOLApiError:
                continue
            order["status"] = "partial" if order["filled_quantity"] else "cancelled"
            quote, book, term, _ = self._market(order["symbol"], "sell")
            limit = self._sell_limit(book, quote["last"]) or round_down(quote["last"] * config.SELL_FLOOR)
            retry = {**order, "quantity": order["quantity"] - order["filled_quantity"], "limit_price": limit,
                     "settlement_term": term, "order_id": None, "status": "rejected", "filled_quantity": 0.0,
                     "avg_price": 0.0, "message": "Salida reenviada a precio actual", "repriced": True}
            with self.lock:
                run["orders"].append(retry)
            self._send(retry)

    # ================================================================== seguimiento, cierre y vistas
    def _sync(self, ops):
        """Seguimiento sin loops: se hace cada vez que se pide el overview."""
        by_id = {op["order_id"]: op for op in ops}
        with self.lock:
            runs = [r for r in self.runs.values() if r["status"] == "open"]
            takes = [p for p in self.protections.values() if p["active"] and p["type"] == "take_profit"]
        for run in runs:
            self._apply_ops(run, ops)
            if run["kind"] == "ladder":
                self._sync_ladder(run)
            self._reprice_exits(run)
        for protection in takes:
            live = by_id.get(protection["order_id"])
            if not live or live["status"] not in ("filled", "cancelled"):
                continue
            protection["active"] = False
            if live["status"] != "filled":
                continue
            run = self.runs.get(protection["run_id"])
            with self.lock:
                for stop in self.protections.values():
                    if stop["active"] and stop["type"] == "stop_loss" and stop["run_id"] == protection["run_id"] \
                            and stop["symbol"] == protection["symbol"]:
                        stop["active"] = False
                if run:
                    run["orders"].append({"symbol": protection["symbol"], "side": "sell",
                                          "quantity": live["filled_quantity"], "limit_price": protection["trigger_price"],
                                          "settlement_term": live.get("term", ""), "order_id": live["order_id"],
                                          "status": "filled", "filled_quantity": live["filled_quantity"],
                                          "avg_price": live["avg_price"], "fees": 0.0, "stop": None, "take": None,
                                          "message": "Take profit ejecutado", "role": "take"})
        for run in runs:
            self._close_if_flat(run)

    def _sync_ladder(self, run):
        for order in list(run["orders"]):
            if order["role"] == "rung" and order["filled_quantity"] > 0 and not order.get("handled"):
                order["handled"] = True
                for other in run["orders"]:
                    if other is not order and other["role"] == "rung" and other["symbol"] == order["symbol"] \
                            and other["status"] in OPEN and other["order_id"]:
                        try:
                            self.broker.cancel_order(other["order_id"])
                            other["status"] = "cancelled"
                        except IOLApiError:
                            pass
                self._protect(run, order)
        if time.time() > run.get("ladder_expires", float("inf")):
            for order in run["orders"]:
                if order["role"] == "rung" and order["status"] in OPEN and order["order_id"]:
                    try:
                        self.broker.cancel_order(order["order_id"])
                        order["status"], order["message"] = "cancelled", "Venció a los 15 minutos"
                    except IOLApiError:
                        pass
            run["ladder_expires"] = float("inf")

    def _run_positions(self, run):
        """Tenencia neta de la jugada por título: comprar AL30 y vender AL30D se cancelan."""
        held = {}
        for order in run["orders"]:
            sign = 1 if order["side"] == "buy" else -1
            symbol = self.base(order["symbol"])
            held[symbol] = held.get(symbol, 0.0) + sign * order["filled_quantity"]
        return held

    def _close_if_flat(self, run):
        if run["status"] != "open" or run["kind"] == "protect":
            return
        pending = any(o["status"] in OPEN and o["order_id"] for o in run["orders"])
        filled = any(o["filled_quantity"] > 0 for o in run["orders"])
        if not pending and (not filled or all(q <= 1e-9 for q in self._run_positions(run).values())):
            run["status"] = "closed"
            run.setdefault("closed_at", _now())

    def _close_sold_runs(self, keep):
        """Después de «Vender todo», las jugadas cuyos títulos ya no están en cartera quedan cerradas."""
        held = {p["symbol"] for p in self.broker.positions() if p["quantity"] > 0}
        for run in list(self.runs.values()):
            if run is keep or run["status"] != "open" or run["kind"] in ("protect", "ladder", "fx"):
                continue
            symbols = {s for s, q in self._run_positions(run).items() if q > 1e-9}
            if symbols and not symbols & held:
                with self.lock:
                    run["status"] = "closed"
                    run.setdefault("closed_at", _now())
                    run["notes"].append("Vendida con «Vender todo»")

    def close_run(self, body):
        run = self.runs.get(str(body.get("run_id") or ""))
        if not run:
            raise EngineError("Esa jugada no existe.", 404)
        if run["status"] != "open":
            return self._result(run)
        if not self.allow_orders:
            raise EngineError("El envío de órdenes está desactivado (IOL_ALLOW_ORDERS=1).", 403)
        for order in run["orders"]:
            if order["order_id"] and order["side"] == "buy" and order["status"] in OPEN:
                try:
                    self.broker.cancel_order(order["order_id"])
                    order["status"] = "partial" if order["filled_quantity"] else "cancelled"
                except IOLApiError as exc:
                    run["notes"].append(f"No se pudo cancelar {order['symbol']}: {exc}")
        self._cancel_takes(run_id=run["run_id"])   # primero liberar los títulos
        with self.lock:
            for protection in self.protections.values():
                if protection["active"] and protection["run_id"] == run["run_id"]:
                    protection["active"] = False
        self._apply_ops(run, self._safe_operations())
        for symbol, qty in self._run_positions(run).items():
            qty = min(qty, self._held(symbol))
            if qty <= 0:
                continue
            self._free_units(symbol)
            quote, book, term, _ = self._market(symbol, "sell")
            limit = self._sell_limit(book, quote["last"]) or round_down(quote["last"] * config.SELL_FLOOR)
            order = {"symbol": symbol, "side": "sell", "quantity": qty, "limit_price": limit, "settlement_term": term,
                     "order_id": None, "status": "rejected", "filled_quantity": 0.0, "avg_price": 0.0, "fees": 0.0,
                     "stop": None, "take": None, "message": "Cierre", "role": "close"}
            with self.lock:
                run["orders"].append(order)
            self._send(order)
        self._follow(run)
        run["status"], run["closed_at"] = "closed", _now()
        self._log_run(run)
        return self._result(run)

    def _open_exposure(self):
        exposure = 0.0
        for run in list(self.runs.values()):
            if run["status"] != "open":
                continue
            for symbol, qty in self._run_positions(run).items():
                last = (self.cache.get(symbol) or {}).get("last") or 0.0
                exposure += max(0.0, qty) * last / factor(symbol)
        return exposure

    def _pnl(self, run):
        bought = sold = fees = open_value = 0.0
        for symbol, qty in self._run_positions(run).items():
            last = (self.cache.get(symbol) or {}).get("last") or 0.0
            open_value += max(0.0, qty) * last / factor(symbol)
        for order in run["orders"]:
            if order["filled_quantity"] <= 0:
                continue
            gross = order["filled_quantity"] * (order["avg_price"] or order["limit_price"]) / factor(order["symbol"])
            full = order["filled_quantity"] >= order["quantity"] and order.get("fees")
            fees += order["fees"] if full else gross * config.FEE_PER_SIDE
            if order["side"] == "buy":
                bought += gross
            else:
                sold += gross
        if not any(o["side"] == "buy" and o["filled_quantity"] > 0 for o in run["orders"]):
            # Venta de algo que ya estaba en cartera: el resultado es contra su costo, no lo cobrado.
            for order in run["orders"]:
                if order["side"] == "sell" and order["filled_quantity"] > 0 and order.get("cost_price"):
                    bought += order["filled_quantity"] * order["cost_price"] / factor(order["symbol"])
            if not bought:
                return 0.0, 0.0
        net = sold + open_value - bought - fees - open_value * config.FEE_PER_SIDE
        return round(net, 2), round(net / bought * 100, 2) if bought else 0.0

    def _exit_pnl(self, run):
        """Resultado de vender lo que ya estaba en cartera: lo cobrado contra el costo, en pesos."""
        mep = self._mep() or 0.0
        sold = cost = fees = 0.0
        for order in run["orders"]:
            if order["side"] != "sell" or order["filled_quantity"] <= 0 or not order.get("cost_price"):
                continue
            rate, per = (mep if self.currency(order["symbol"]) == "USD" else 1.0), factor(order["symbol"])
            gross = order["filled_quantity"] * (order["avg_price"] or order["limit_price"]) / per * rate
            full = order["filled_quantity"] >= order["quantity"] and order.get("fees")
            fees += order["fees"] * rate if full else gross * config.FEE_PER_SIDE
            sold += gross
            cost += order["filled_quantity"] * order["cost_price"] / per * rate
        net = sold - cost - fees
        return round(net, 2), round(net / cost * 100, 2) if cost else 0.0

    def _result(self, run):
        in_usd = any(self.currency(o["symbol"]) == "USD" for o in run["orders"])
        if run["kind"] == "sell_all":
            net, pct = self._exit_pnl(run)
        else:
            net, pct = self._fx_pnl(run) if run["kind"] == "fx" or in_usd else self._pnl(run)
        status = run["status"]
        if status == "closed" and run["orders"] and not any(o["filled_quantity"] > 0 for o in run["orders"]) \
                and any(o["status"] == "rejected" for o in run["orders"]):
            status = "rejected"   # que no parezca hecha: no se ejecutó nada
        keys = ("symbol", "side", "quantity", "limit_price", "settlement_term", "order_id", "status",
                "filled_quantity", "avg_price", "stop", "take", "message", "role")
        return {"run_id": run["run_id"], "play_title": run["play_title"], "kind": run["kind"],
                "headline": run["headline"], "status": status, "created_at": run["created_at"],
                "pnl_net_ars": net, "pnl_net_pct": pct, "notes": run["notes"], "fx": run.get("fx"),
                "orders": [{**{k: o.get(k) for k in keys}, "currency": o.get("currency") or self.currency(o["symbol"])}
                           for o in run["orders"]]}

    def _log_run(self, run):
        try:
            with (self.data_dir / "event_log.jsonl").open("a", encoding="utf-8") as fh:
                fh.write(json.dumps({"at": _now(), **self._result(run)}, ensure_ascii=False) + "\n")
        except OSError as exc:
            self.last_error = f"Bitácora: {exc}"

    def overview(self):
        balances, positions, equity, mep = self.account()
        ops = self._safe_operations()
        self._sync(ops)
        start = self._day_start(equity)
        with self.lock:
            order_run = {o["order_id"]: r["run_id"] for r in self.runs.values() for o in r["orders"] if o["order_id"]}
            guarded = {p["symbol"] for p in self.protections.values() if p["active"]}
            protections = [{k: p[k] for k in ("id", "run_id", "symbol", "type", "trigger_price", "quantity")}
                           for p in self.protections.values() if p["active"]]
            runs = [self._result(r) for r in sorted(self.runs.values(), key=lambda r: r["created_ts"], reverse=True)]
        return {"mode": "mock" if self.broker.mode == "mock" else "sim", "orders_enabled": self.allow_orders,
                "equity_start_ars": round(start, 2), "equity_now_ars": equity,
                "pnl_ars": round(equity - start, 2), "pnl_pct": round((equity / start - 1) * 100, 2) if start else 0.0,
                "usd_valued_at_mep": round(mep, 2) if mep else None,
                "cash": {"t0": balances["ARS"]["t0"], "t1": balances["ARS"]["t1"], "usd": balances["USD"]["total"]},
                "positions": [{**p, "protected": p["symbol"] in guarded} for p in positions],
                "open_orders": [{**op, "run_id": order_run.get(op["order_id"])} for op in ops
                                if op["status"] in ("pending", "partial")],
                "protections": protections, "runs": runs, "fx": self._fx_summary(),
                "last_error": self.last_error, "updated_at": _now()}

    def _fx_summary(self):
        """Lo justo del radar para un aviso en la pantalla principal (sin escanear)."""
        cache = self._arb_cache
        if not cache:
            return None
        best = cache["opportunities"][0] if cache["opportunities"] else None
        return {"mep_ref": cache["mep_ref"], "cheapest_buy": cache["cheapest_buy"], "best_sell": cache["best_sell"],
                "best_rulo": best, "age_s": round(time.time() - self._arb_ts)}

    def cancel(self, body):
        order_id = str(body.get("order_id") or "")
        if not order_id:
            raise EngineError("Falta order_id.")
        cancelled = self.broker.cancel_order(order_id)
        with self.lock:
            for protection in self.protections.values():
                if protection["order_id"] == order_id:
                    protection["active"] = False
            for run in self.runs.values():
                for order in run["orders"]:
                    if order["order_id"] == order_id and order["status"] in OPEN:
                        order["status"] = "partial" if order["filled_quantity"] else "cancelled"
        return {"order_id": order_id, "status": "cancelled" if cancelled else "unknown"}

    def delete_protection(self, body):
        protection = self.protections.get(str(body.get("id") or ""))
        if not protection or not protection["active"]:
            raise EngineError("Esa protección no existe o ya no está activa.", 404)
        if protection["type"] == "take_profit" and protection["order_id"]:
            try:
                self.broker.cancel_order(protection["order_id"])
            except IOLApiError:
                pass
        protection["active"] = False
        return {"id": protection["id"], "deleted": True}

    def shock(self, body):
        if self.broker.mode != "mock":
            raise EngineError("El shock solo existe en modo mock.", 403)
        symbols = [str(s).upper() for s in body.get("symbols") or []]
        moved = self.broker.shock(symbols, float(body.get("pct") or 0))
        for symbol in moved:
            self.refresh_quote(symbol)
            self.check_stops(symbol)
        return {"moved": moved}

    def health(self):
        return {"status": "ok", "mode": "mock" if self.broker.mode == "mock" else "sim",
                "source": "mock" if self.broker.mode == "mock" else "api_iol", "orders_enabled": self.allow_orders}

    def trace(self):
        return {"calls": list(getattr(self.broker, "trace", []))[-60:]}

    # ================================================================== vigía
    def start_watcher(self):
        thread = threading.Thread(target=self._watch_loop, name="vigia", daemon=True)
        thread.start()
        return thread

    def stop_watcher(self):
        self._stop.set()

    def _watch_loop(self):
        """Una cotización por vuelta. Los activos con stop se miran el doble."""
        index = 0
        while not self._stop.is_set():
            with self.lock:
                stops = [p["symbol"] for p in self.protections.values() if p["active"] and p["type"] == "stop_loss"]
            symbols = stops + self.play_symbols()
            symbol = symbols[index % len(symbols)]
            index += 1
            try:
                self.refresh_quote(symbol)
                self.check_stops(symbol)
            except Exception as exc:   # el vigía no se cae nunca; el error queda a la vista
                self.last_error = f"Vigía ({symbol}): {exc}"
            self._stop.wait(config.WATCH_INTERVAL_S)
