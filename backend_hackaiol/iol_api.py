"""Cliente de la API REST de IOL (https://api.iolinversiones.com). Solo biblioteca estándar.

Todas las respuestas vienen como {"meta", "data", "error"}. El cliente devuelve `data` ya
normalizado para el motor, con los mismos nombres que usa el broker simulado (mock_broker.py).
"""
import json
import re
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from collections import deque
from datetime import date

import config

# El "Python-urllib" de fábrica es una firma que muchos firewalls bloquean con 403.
USER_AGENT = "Mozilla/5.0 (compatible; Brujula/1.0; HackaIOL)"


class IOLApiError(Exception):
    """Error de IOL con un mensaje listo para mostrar."""


class _Unauthorized(Exception):
    pass


class RateLimiter:
    """Espacia las llamadas para no superar N por segundo. Es seguro entre hilos."""

    def __init__(self, per_second):
        self.interval = 1.0 / per_second
        self.lock = threading.Lock()
        self.next_at = 0.0

    def wait(self):
        with self.lock:
            now = time.monotonic()
            if now < self.next_at:
                time.sleep(self.next_at - now)
                now = self.next_at
            self.next_at = now + self.interval


def today():
    return date.today().isoformat()


def _num(value, default=0.0):
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


_BOND_WORDS = ("bono", "bond", "letra", "lecap", "boncap", "titulo", "título", "public", "fixed", "obligacion", "obligación", "debt")


def _is_bond(symbol, instrument):
    """Bonos y letras cotizan cada 100 VN. La lista fija de config no cubre todo lo que puede haber en la
    cartera (TX26, LECAP, provinciales...): se mira también el tipo que informa IOL."""
    if (symbol or "") in config.KNOWN_BONDS:
        return True
    kind = " ".join(str(instrument.get(k) or "") for k in ("type", "asset_class", "instrument_type", "category")).lower()
    return any(w in kind for w in _BOND_WORDS)


def _money(value):
    return _num(value.get("value")) if isinstance(value, dict) else _num(value)


def _snippet(raw):
    """Lo que IOL devolvió, en texto plano y corto (una página HTML de un firewall, por ejemplo)."""
    text = raw.decode("utf-8", "replace") if isinstance(raw, bytes) else str(raw or "")
    text = re.sub(r"<(script|style)\b.*?</\1>", " ", text, flags=re.S | re.I)
    text = re.sub(r"<[^>]+>", " ", text)
    return " ".join(text.split())[:200]


def _error_text(payload, status, raw=b""):
    error = payload.get("error") if isinstance(payload, dict) else None
    if isinstance(error, str) and error:
        return f"IOL respondió {status}: {error}"
    if isinstance(error, dict):
        message = error.get("message") or ""
        details = error.get("details")
        if details:
            message = f"{message} ({details})" if message else str(details)
        if message:
            return f"{message} (error {status})" if status and status >= 400 else message
    if status == 401:
        return "IOL rechazó las credenciales (error 401)."
    if status == 429:
        return "IOL pidió bajar la frecuencia de llamadas."
    snippet = _snippet(raw)
    if status == 403:
        lower = snippet.lower()
        firewall = any(m in lower for m in ("cloudflare", "attention required", "access denied", "request blocked",
                                            "forbidden", "waf"))
        reason = "acceso prohibido" + (", parece un firewall" if firewall else "")
        return f"IOL respondió 403 ({reason})" + (f": {snippet}" if snippet else ".")
    return f"IOL respondió con error {status}" + (f": {snippet}" if snippet else ".")


def _levels(rows):
    out = []
    for row in rows or []:
        price, size = _num(row.get("price")), _num(row.get("size"))
        if price > 0 and size > 0:
            out.append({"price": price, "size": size})
    return out


def _side(text):
    text = str(text or "").lower()
    if "venta" in text or "sell" in text or "sale" in text:
        return "sell"
    return "buy"


def _status(raw, ordered, filled):
    raw = str(raw or "").lower()
    if raw in ("completed", "finished", "terminada", "ejecutada"):
        return "filled"
    if raw in ("cancelled", "canceled", "cancelada"):
        return "cancelled"
    if raw in ("rejected", "rechazada"):
        return "rejected"
    if filled and ordered and filled < ordered:
        return "partial"
    return "pending"


class IOLApi:
    mode = "api"

    def __init__(self, base_url, username, password):
        if not username or not password:
            raise IOLApiError("Faltan IOL_USERNAME e IOL_PASSWORD en las variables de entorno.")
        self.base = base_url
        self._user, self._password = username, password
        self._token = self._refresh = None
        self._expires = 0.0
        self._auth_lock = threading.Lock()
        self.reads = RateLimiter(config.READS_PER_SECOND)
        self.ops = RateLimiter(config.ORDERS_PER_SECOND)
        self.trace = deque(maxlen=200)
        self._assets = {}

    # ------------------------------------------------------------------ transporte
    def _request(self, method, path, body=None, query=None, headers=None, auth=True):
        url = self.base + path
        if query:
            url += "?" + urllib.parse.urlencode(query)
        data = json.dumps(body).encode() if body is not None else None
        request = urllib.request.Request(url, data=data, method=method)
        request.add_header("Accept", "application/json")
        request.add_header("User-Agent", USER_AGENT)
        if data is not None:
            request.add_header("Content-Type", "application/json")
        if auth:
            request.add_header("Authorization", f"Bearer {self._token}")
        for key, value in (headers or {}).items():
            request.add_header(key, value)
        started, status = time.monotonic(), None
        try:
            with urllib.request.urlopen(request, timeout=10) as response:
                status = response.status
                payload = json.loads(response.read() or b"{}")
        except urllib.error.HTTPError as exc:
            status = exc.code
            raw = exc.read() or b""
            try:
                payload = json.loads(raw or b"{}")
            except ValueError:
                payload = {}
            if status == 401 and auth:
                raise _Unauthorized() from None
            trace = exc.headers.get("X-IOL-Trace-ID") if exc.headers else None
            text = _error_text(payload, status, raw)
            raise IOLApiError(f"{text} [trace {trace}]" if trace else text) from None
        except (urllib.error.URLError, TimeoutError, OSError) as exc:
            raise IOLApiError("No se pudo conectar con la API de IOL.") from exc
        finally:
            # El trace guarda método, ruta, estado y demora. Nunca el cuerpo ni los headers.
            self.trace.append({"at": time.strftime("%H:%M:%S"), "method": method, "path": path,
                               "status": status, "ms": int((time.monotonic() - started) * 1000)})
        if isinstance(payload, dict) and payload.get("error"):
            raise IOLApiError(_error_text(payload, status))
        return payload.get("data") if isinstance(payload, dict) else payload

    def _ensure_token(self):
        with self._auth_lock:
            if self._token and time.time() < self._expires - 60:
                return
            data = None
            if self._refresh:
                try:
                    data = self._request("POST", "/auth/token", {"grant_type": "refresh_token",
                                                                 "refresh_token": self._refresh}, auth=False)
                except IOLApiError:
                    data = None
            if data is None:
                try:
                    data = self._request("POST", "/auth/token", {"grant_type": "password", "username": self._user,
                                                                 "password": self._password}, auth=False)
                except IOLApiError as exc:
                    raise IOLApiError(f"Login en IOL: {exc}") from None
            self._token = data["access_token"]
            self._refresh = data.get("refresh_token")
            self._expires = time.time() + _num(data.get("expires_in"), 600)

    def _call(self, method, path, body=None, query=None, headers=None, limiter=None):
        (limiter or self.reads).wait()
        self._ensure_token()
        try:
            return self._request(method, path, body, query, headers)
        except _Unauthorized:
            self._token = None
            self._ensure_token()
            return self._request(method, path, body, query, headers)

    # ------------------------------------------------------------------ cuenta
    def health(self):
        return self._request("GET", "/health", auth=False)

    def balances(self):
        data = self._call("GET", "/broker/accounts/AR/balances") or {}

        def cash(block):
            available, totals = block.get("available") or {}, block.get("totals") or {}
            return {"t0": _num(available.get("t0")), "t1": _num(available.get("t1")),
                    "total": round(sum(_num(v) for v in totals.values()), 2)}

        return {"ARS": cash(data.get("ars") or {}), "USD": cash(data.get("usd") or {})}

    def positions(self):
        data = self._call("GET", "/broker/accounts/AR/positions", query={"valuation_currency": "ARS"}) or {}
        out = []
        for row in data.get("positions") or []:
            instrument = row.get("instrument") or {}
            cost, market = row.get("cost_basis") or {}, row.get("market_value") or {}
            profit, availability = row.get("profit_loss") or {}, row.get("availability") or {}
            symbol = instrument.get("symbol")
            quantity = _num(row.get("quantity"))
            available = availability.get("quantity_available")
            price, avg = _num(market.get("current_price")), _num(cost.get("average_entry_price"))
            # Los bonos cotizan cada 100 VN, y en el simulador total_cost y unrealized_pl vienen sin dividir
            # por 100 (800 GD35 daban ARS 90 millones). Se valúa con cantidad x precio / factor.
            per = config.BOND_PRICE_FACTOR if _is_bond(symbol, instrument) else 1
            if price > 0:
                value = quantity * price / per
                pnl = quantity * (price - avg) / per if avg > 0 else _num(profit.get("unrealized_pl")) / per
            else:
                value = (_num(cost.get("total_cost")) + _num(profit.get("unrealized_pl"))) / per
                pnl = _num(profit.get("unrealized_pl")) / per
            out.append({
                "symbol": symbol,
                "type": instrument.get("type") or instrument.get("asset_class") or "",
                "quantity": quantity,
                "available": quantity if available is None else _num(available),
                "price": price,
                "avg_price": avg,
                "value_ars": round(value, 2),
                "pnl_ars": round(pnl, 2),
            })
        return out

    def operations(self, day=None):
        day = day or today()
        data = self._call("GET", "/broker/accounts/activities/operations",
                          query={"start_date": day, "end_date": day}) or []
        out = []
        for row in data:
            order, executed = row.get("order") or {}, row.get("executed") or {}
            ordered, filled = _num(order.get("qty")), _num(executed.get("qty"))
            out.append({
                "order_id": str(row.get("order_id")),
                "symbol": row.get("symbol"),
                "side": _side(row.get("type")),
                "status": _status(row.get("status"), ordered, filled),
                "quantity": ordered,
                "limit_price": _num(order.get("price")),
                "filled_quantity": filled,
                "avg_price": _num(executed.get("price")),
                "amount": _num(executed.get("amount")),
                "term": row.get("term") or "",
                "created_at": row.get("order_date") or "",
            })
        return out

    # ------------------------------------------------------------------ mercado
    def quote(self, symbol, term=None):
        term = (term or config.SETTLEMENT).upper()
        data = self._call("GET", f"/broker/market-data/{urllib.parse.quote(symbol)}/quote",
                          query={"market": "BCBA", "term": term}) or {}
        prices, change = data.get("prices") or {}, data.get("change") or {}
        last = _num(prices.get("current")) or _num(prices.get("close"))
        previous = _num(prices.get("previous_close"))
        day_change = (last / previous - 1) * 100 if previous > 0 and last > 0 else _num(change.get("percent"))
        return {"symbol": symbol, "term": term, "last": last, "previous_close": previous,
                "day_change_pct": round(day_change, 4), "lot_size": _num(data.get("lot_size"), 1),
                "updated": str(data.get("last_updated") or ""), "currency": data.get("currency") or "ARS"}

    def depth(self, symbol, term=None):
        term = (term or config.SETTLEMENT).upper()
        data = self._call("GET", f"/broker/market-data/{urllib.parse.quote(symbol)}/depth",
                          query={"market": "BCBA", "term": term}) or {}
        return {"bids": sorted(_levels(data.get("bids")), key=lambda level: -level["price"]),
                "asks": sorted(_levels(data.get("asks")), key=lambda level: level["price"]),
                "updated": str(data.get("last_updated") or "")}

    def asset(self, symbol):
        if symbol not in self._assets:
            data = self._call("GET", f"/broker/assets/{urllib.parse.quote(symbol)}", query={"market": "BCBA"}) or {}
            info = data.get("trading_info") or {}
            self._assets[symbol] = {"type": str(data.get("asset_type") or ""),
                                    "lot_size": _num(info.get("lot_size"), 1) or 1,
                                    "min_quantity": _num(info.get("minimum_quantity"), 1) or 1}
        return self._assets[symbol]

    # ------------------------------------------------------------------ órdenes
    @staticmethod
    def _order_body(symbol, side, quantity, limit_price, term):
        return {"symbol": symbol, "market_id": "BCBA", "side": side, "order_type": "limit",
                "quantity": quantity, "limit_price": limit_price, "due_date": today(),
                "settlement_term": term.upper()}

    def estimate(self, symbol, side, quantity, limit_price, term):
        data = self._call("POST", "/broker/orders/estimate",
                          body=self._order_body(symbol, side, quantity, limit_price, term)) or {}
        regulatory = data.get("regulatory_fees") or {}
        fees = _money(data.get("commission")) + _money(regulatory.get("market_fee")) + _money(regulatory.get("vat"))
        return {"amount": round(_money(data.get("amount")), 2), "fees": round(fees, 2)}

    def place_order(self, symbol, side, quantity, limit_price, term):
        # La clave de idempotencia hace seguro el reintento: IOL no duplica la orden.
        key = str(uuid.uuid4())
        body = self._order_body(symbol, side, quantity, limit_price, term)
        for attempt in (1, 2):
            try:
                data = self._call("POST", "/broker/orders", body=body, headers={"X-Idempotency-Key": key},
                                  limiter=self.ops) or {}
                break
            except IOLApiError as exc:
                if attempt == 2 or "conectar" not in str(exc):
                    raise
        if data.get("successful_purchase") is False:
            detail = "; ".join(m.get("message", "") for m in data.get("messages") or []) or "sin detalle"
            raise IOLApiError(f"IOL rechazó la orden: {detail}")
        if not data.get("order_id"):
            raise IOLApiError("IOL no devolvió el número de orden.")
        return str(data["order_id"])

    # ------------------------------------------------------------------ plata quieta: cauciones y FCI
    def repo_terms(self, currency="ARS"):
        data = self._call("GET", "/broker/market-data/repos/terms", query={"currency": currency}) or []
        return [{"term_id": t.get("term_id"), "days": int(_num(t.get("term_days"))),
                 "min": _num(t.get("min_amount")), "max": _num(t.get("max_amount")),
                 "due_date": str(t.get("due_date") or "")} for t in data if isinstance(t, dict)]

    def repo_quotes(self, term_id, currency="ARS"):
        data = self._call("GET", "/broker/market-data/repos/quotes",
                          query={"term_id": term_id, "currency": currency}) or []
        out = []
        for row in sorted((r for r in data if isinstance(r, dict)), key=lambda r: _num(r.get("position"))):
            bid, ask = row.get("bid") or {}, row.get("ask") or {}
            out.append({"bid": _num(bid.get("rate")), "bid_amount": _num(bid.get("amount")),
                        "ask": _num(ask.get("rate")), "ask_amount": _num(ask.get("amount"))})
        return out

    @staticmethod
    def _repo_body(term_id, amount, rate, currency):
        body = {"term_id": term_id, "currency": currency, "amount": amount,
                "price_type": "limit" if rate else "market"}
        if rate:
            body["rate"] = rate
        return body

    def repo_estimate(self, term_id, amount, rate=None, currency="ARS"):
        data = self._call("POST", "/broker/repos/estimate", body=self._repo_body(term_id, amount, rate, currency)) or []
        rows = data if isinstance(data, list) else [data]
        return {"fees": round(sum(_num(r.get("amount")) + _num(r.get("vat_amount")) for r in rows if isinstance(r, dict)), 2)}

    def place_repo(self, term_id, amount, rate=None, currency="ARS"):
        key = str(uuid.uuid4())
        data = self._call("POST", "/broker/repos", body=self._repo_body(term_id, amount, rate, currency),
                          headers={"X-Idempotency-Key": key}, limiter=self.ops) or {}
        if not data.get("order_id"):
            raise IOLApiError("IOL no devolvió el número de la caución.")
        return str(data["order_id"])

    def fund_validate(self, symbol, amount):
        data = self._call("POST", "/broker/mutual-funds/subscriptions/validate",
                          body={"symbol": symbol, "amount": amount}) or {}
        return {"valid": bool(data.get("valid")),
                "messages": [m.get("message", "") for m in data.get("messages") or [] if isinstance(m, dict)]}

    def fund_subscribe(self, symbol, amount):
        key = str(uuid.uuid4())
        data = self._call("POST", "/broker/mutual-funds/subscriptions", body={"symbol": symbol, "amount": amount},
                          headers={"X-Idempotency-Key": key}, limiter=self.ops) or {}
        if not data.get("successful") or not data.get("transaction_id"):
            detail = "; ".join(m.get("message", "") for m in data.get("messages") or [] if isinstance(m, dict))
            raise IOLApiError(f"IOL rechazó la suscripción: {detail or 'sin detalle'}")
        return str(data["transaction_id"])

    def cancel_order(self, order_id):
        data = self._call("DELETE", f"/broker/orders/{urllib.parse.quote(str(order_id))}", limiter=self.ops) or {}
        return bool(data.get("cancelled"))
