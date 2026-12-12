"""Broker en memoria con la misma interfaz que IOLApi. Sirve para tests y para la demo sin credenciales.

Precios: cierres BCBA del 10/12/2026. Las especies en dólares (D, MEP) y en cable (C) se derivan del
precio en pesos con un dólar implícito de demo distinto para cada una, así el radar tiene qué mostrar.
Las puntas se arman a ±0,2% del último. Una compra límite se ejecuta si el límite alcanza la punta
vendedora; una venta, si alcanza la compradora. Si no, queda pendiente y reserva saldo o títulos
hasta que se ejecuta o se cancela.

AL30D y AL30C son el mismo título que AL30: la tenencia se lleva en la especie en pesos y la plata,
en la moneda de la especie que se opera.
"""
import itertools
import threading
from collections import deque
from datetime import date, datetime

import config
from iol_api import IOLApiError

PRICES = {
    "YPFD": 5885.0, "VIST": 29640.0, "PAMP": 4457.5, "TGSU2": 7515.0, "CEPU": 1871.0,
    "GGAL": 4887.5, "BMA": 9495.0, "BBAR": 5230.0, "SUPV": 1748.0, "TXAR": 691.0,
    "SPY": 20680.0, "QQQ": 55700.0, "GLD": 11860.0, "NVDA": 9265.0, "AAPL": 29960.0,
    "MSFT": 25900.0, "GOOGL": 8250.0, "META": 47380.0, "AMZN": 3032.5, "MELI": 20690.0,
    "KO": 33340.0, "WMT": 12100.0, "AL30": 84860.0, "GD30": 87750.0,
}
# Dólar implícito de demo por especie en dólares: (especie en pesos, pesos por dólar).
DEMO_FX = {"AL30D": ("AL30", 1670.5), "GD30D": ("GD30", 1662.0), "SPYD": ("SPY", 1674.5), "QQQD": ("QQQ", 1668.0),
           "AAPLD": ("AAPL", 1666.0), "NVDAD": ("NVDA", 1671.0), "MELID": ("MELI", 1664.0), "KOD": ("KO", 1669.0),
           "AL30C": ("AL30", 1695.0), "GD30C": ("GD30", 1693.0)}
for _symbol, (_base, _rate) in DEMO_FX.items():
    PRICES[_symbol] = round(PRICES[_base] / _rate, 2)
BASE = {symbol: base for symbol, (base, _) in DEMO_FX.items()}
USD_SYMBOLS = set(DEMO_FX)
FEE_RATE = 0.007


def factor(symbol):
    return config.BOND_PRICE_FACTOR if symbol in config.KNOWN_BONDS else 1


def base(symbol):
    return BASE.get(symbol, symbol)


def currency(symbol):
    return "USD" if symbol in USD_SYMBOLS else "ARS"


class MockBroker:
    mode = "mock"

    def __init__(self, cash_ars=1_000_000.0, cash_usd=500.0, positions=None):
        self.lock = threading.RLock()
        self.last = dict(PRICES)
        self.previous = dict(PRICES)
        self.cash = {"ARS": cash_ars, "USD": cash_usd}
        start = positions if positions is not None else {"GGAL": (200, 4700.0), "YPFD": (100, 5600.0),
                                                         "SPY": (20, 20000.0)}
        self.holdings = {s: {"qty": float(q), "avg": float(p)} for s, (q, p) in start.items()}
        self.orders = {}
        self.sequence = itertools.count(1001)
        self.trace = deque(maxlen=200)
        self.depth_size = 1000.0

    # ------------------------------------------------------------------ ayudas
    def _check(self, symbol):
        if symbol not in self.last:
            raise IOLApiError(f"{symbol}: símbolo desconocido en el broker simulado.")

    def _book(self, symbol):
        last = self.last[symbol]
        return round(last * 0.998, 2), round(last * 1.002, 2)

    def _reserved_cash(self, cur="ARS"):
        return sum(o["reserve"] for o in self.orders.values()
                   if o["status"] == "pending" and o["side"] == "buy" and currency(o["symbol"]) == cur)

    def _reserved_units(self, symbol):
        return sum(o["quantity"] for o in self.orders.values()
                   if o["status"] == "pending" and o["side"] == "sell" and base(o["symbol"]) == base(symbol))

    def _log(self, method, path):
        self.trace.append({"at": datetime.now().strftime("%H:%M:%S"), "method": method, "path": path,
                           "status": 200, "ms": 0})

    # ------------------------------------------------------------------ cuenta
    def balances(self):
        with self.lock:
            self._log("GET", "/broker/accounts/AR/balances")
            free = round(self.cash["ARS"] - self._reserved_cash("ARS"), 2)
            free_usd = round(self.cash["USD"] - self._reserved_cash("USD"), 2)
            # Lo colocado en caución o FCI sale del disponible pero sigue siendo del cliente.
            placed = getattr(self, "idle_placed", 0.0)
            return {"ARS": {"t0": free, "t1": 0.0, "total": round(self.cash["ARS"] + placed, 2)},
                    "USD": {"t0": free_usd, "t1": 0.0, "total": round(self.cash["USD"], 2)}}

    def positions(self):
        with self.lock:
            self._log("GET", "/broker/accounts/AR/positions")
            out = []
            for symbol, h in self.holdings.items():
                if h["qty"] <= 0:
                    continue
                last = self.last[symbol]
                out.append({"symbol": symbol, "type": "Bonos" if factor(symbol) > 1 else "Acciones",
                            "quantity": h["qty"], "available": h["qty"] - self._reserved_units(symbol),
                            "price": last, "avg_price": h["avg"],
                            "value_ars": round(h["qty"] * last / factor(symbol), 2),
                            "pnl_ars": round(h["qty"] * (last - h["avg"]) / factor(symbol), 2)})
            return out

    def operations(self, day=None):
        with self.lock:
            self._log("GET", "/broker/accounts/activities/operations")
            return [{k: o[k] for k in ("order_id", "symbol", "side", "status", "quantity", "limit_price",
                                       "filled_quantity", "avg_price", "amount", "term", "created_at")}
                    for o in self.orders.values()]

    # ------------------------------------------------------------------ mercado
    def quote(self, symbol, term=None):
        with self.lock:
            self._check(symbol)
            self._log("GET", f"/broker/market-data/{symbol}/quote")
            last, previous = self.last[symbol], self.previous[symbol]
            return {"symbol": symbol, "term": (term or config.SETTLEMENT).upper(), "last": last,
                    "previous_close": previous, "day_change_pct": round((last / previous - 1) * 100, 4),
                    "lot_size": 1.0, "updated": date.today().isoformat() + "T12:00:00",
                    "currency": currency(symbol)}

    def depth(self, symbol, term=None):
        with self.lock:
            self._check(symbol)
            self._log("GET", f"/broker/market-data/{symbol}/depth")
            bid, ask = self._book(symbol)
            size = self.depth_size * (100 if factor(symbol) > 1 else 1)
            return {"bids": [{"price": bid, "size": size}], "asks": [{"price": ask, "size": size}],
                    "updated": date.today().isoformat() + "T12:00:00"}

    def asset(self, symbol):
        self._check(symbol)
        return {"type": "Bonos" if factor(symbol) > 1 else "Acciones", "lot_size": 1.0, "min_quantity": 1.0}

    # ------------------------------------------------------------------ órdenes
    def estimate(self, symbol, side, quantity, limit_price, term):
        self._check(symbol)
        self._log("POST", "/broker/orders/estimate")
        gross = quantity * limit_price / factor(symbol)
        return {"amount": round(gross, 2), "fees": round(gross * FEE_RATE, 2)}

    def place_order(self, symbol, side, quantity, limit_price, term):
        with self.lock:
            self._check(symbol)
            self._log("POST", "/broker/orders")
            if quantity <= 0 or limit_price <= 0:
                raise IOLApiError("Cantidad y precio tienen que ser positivos.")
            reserve, cur = 0.0, currency(symbol)
            if side == "buy":
                reserve = quantity * limit_price / factor(symbol) * (1 + FEE_RATE)
                if reserve > self.cash[cur] - self._reserved_cash(cur) + 0.01:
                    raise IOLApiError("Saldo insuficiente en pesos." if cur == "ARS" else "Saldo insuficiente en dólares.")
            else:
                held = self.holdings.get(base(symbol), {}).get("qty", 0.0) - self._reserved_units(symbol)
                if quantity > held + 1e-9:
                    raise IOLApiError(f"No hay {quantity:g} {symbol} disponibles para vender.")
            order = {"order_id": str(next(self.sequence)), "symbol": symbol, "side": side, "status": "pending",
                     "quantity": float(quantity), "limit_price": float(limit_price), "filled_quantity": 0.0,
                     "avg_price": 0.0, "amount": 0.0, "term": term, "reserve": reserve,
                     "created_at": datetime.now().isoformat(timespec="seconds")}
            self.orders[order["order_id"]] = order
            self._try_fill(order)
            return order["order_id"]

    # ------------------------------------------------------------------ plata quieta (simulado)
    REPO_TERMS = ((1, 1, 34.5), (2, 3, 35.1), (3, 7, 36.0))   # term_id, días, TNA

    def repo_terms(self, currency="ARS"):
        self._log("GET", "/broker/market-data/repos/terms")
        return [{"term_id": t, "days": d, "min": 1000.0, "max": 50_000_000.0, "due_date": ""}
                for t, d, _ in self.REPO_TERMS]

    def repo_quotes(self, term_id, currency="ARS"):
        self._log("GET", "/broker/market-data/repos/quotes")
        rate = next((r for t, _, r in self.REPO_TERMS if t == term_id), None)
        if rate is None:
            raise IOLApiError("Plazo de caución inexistente.")
        return [{"bid": rate - 0.5, "bid_amount": 5_000_000.0, "ask": rate, "ask_amount": 5_000_000.0}]

    def repo_estimate(self, term_id, amount, rate=None, currency="ARS"):
        self._log("POST", "/broker/repos/estimate")
        days = next((d for t, d, _ in self.REPO_TERMS if t == term_id), 1)
        return {"fees": round(amount * 0.0015 * days / 30 * 1.21, 2)}

    def _place_idle(self, amount):
        with self.lock:
            if amount <= 0:
                raise IOLApiError("El monto tiene que ser positivo.")
            if amount > self.cash["ARS"] - self._reserved_cash("ARS") + 0.01:
                raise IOLApiError("Saldo insuficiente en pesos.")
            self.cash["ARS"] -= amount
            self.idle_placed = getattr(self, "idle_placed", 0.0) + amount
            return str(next(self.sequence))

    def place_repo(self, term_id, amount, rate=None, currency="ARS"):
        self._log("POST", "/broker/repos")
        return self._place_idle(amount)

    def fund_validate(self, symbol, amount):
        self._log("POST", "/broker/mutual-funds/subscriptions/validate")
        free = self.cash["ARS"] - self._reserved_cash("ARS")
        ok = 0 < amount <= free + 0.01
        return {"valid": ok, "messages": [] if ok else ["Saldo insuficiente en pesos."]}

    def fund_subscribe(self, symbol, amount):
        self._log("POST", "/broker/mutual-funds/subscriptions")
        return self._place_idle(amount)

    def cancel_order(self, order_id):
        with self.lock:
            self._log("DELETE", f"/broker/orders/{order_id}")
            order = self.orders.get(str(order_id))
            if not order or order["status"] != "pending":
                raise IOLApiError("Esa orden ya no se puede cancelar.")
            order["status"], order["reserve"] = "cancelled", 0.0
            return True

    def _try_fill(self, order):
        bid, ask = self._book(order["symbol"])
        if order["side"] == "buy" and order["limit_price"] >= ask:
            self._fill(order, ask)
        elif order["side"] == "sell" and order["limit_price"] <= bid:
            self._fill(order, bid)

    def _fill(self, order, price):
        symbol, qty = order["symbol"], order["quantity"]
        cur, title = currency(symbol), base(symbol)
        gross = qty * price / factor(symbol)
        fee = gross * FEE_RATE
        holding = self.holdings.setdefault(title, {"qty": 0.0, "avg": 0.0})
        if order["side"] == "buy":
            self.cash[cur] -= gross + fee
            # El costo de la tenencia se lleva en pesos, también si se compró en dólares.
            cost = price if cur == "ARS" else price * self.last[title] / self.last[symbol]
            total = holding["qty"] + qty
            holding["avg"] = (holding["avg"] * holding["qty"] + cost * qty) / total
            holding["qty"] = total
        else:
            self.cash[cur] += gross - fee
            holding["qty"] -= qty
        order.update(status="filled", filled_quantity=qty, avg_price=price, amount=round(gross, 2), reserve=0.0)

    # ------------------------------------------------------------------ demo
    def shock(self, symbols, pct):
        """Simula la reacción a una noticia: mueve el precio y ejecuta lo que corresponda."""
        with self.lock:
            moved = []
            for symbol in symbols:
                if symbol in self.last:
                    self.last[symbol] = round(self.last[symbol] * (1 + pct / 100), 2)
                    moved.append(symbol)
            for order in list(self.orders.values()):
                if order["status"] == "pending" and order["symbol"] in moved:
                    self._try_fill(order)
            return {s: self.last[s] for s in moved}
