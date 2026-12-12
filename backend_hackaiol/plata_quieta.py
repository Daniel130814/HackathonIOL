"""Plata quieta: poner a rendir el efectivo en pesos con cauciones o fondos (FCI) de IOL.

- Cauciones: plazos y tasas reales de la API (/broker/market-data/repos/terms y /quotes). La tasa
  que se muestra es la primera punta del libro; la comisión sale de /broker/repos/estimate.
- Fondos: la API suscribe (IOLCAMA) pero no publica el rendimiento, así que la TNA es de referencia
  (data/plata_quieta.json) y la pantalla lo dice.
- Ejecutar pide confirmación explícita y respeta IOL_ALLOW_ORDERS, como cualquier otra orden.
"""
import json
import time
import uuid
from datetime import datetime

import config
from iol_api import IOLApiError

IDLE_TTL_S = 120
IDLE_CACHE_S = 30
MAX_TERMS = 4


def _days_word(days):
    return "día" if days == 1 else "días"


class IdleCashMixin:
    def _idle_state(self):
        if not hasattr(self, "_idle"):
            self._idle = {"proposals": {}, "cache": None, "cache_ts": 0.0}
        return self._idle

    def _funds(self):
        path = self.data_dir / "plata_quieta.json"
        if not path.exists():
            path = config.DATA_DIR / "plata_quieta.json"
        try:
            return json.loads(path.read_text(encoding="utf-8")).get("fondos") or []
        except (OSError, ValueError):
            return []

    # ------------------------------------------------------------------ opciones
    def idle_options(self, force=False):
        state = self._idle_state()
        cash = self.broker.balances()["ARS"]["t0"]
        if not force and state["cache"] and time.time() - state["cache_ts"] < IDLE_CACHE_S:
            return {**state["cache"], "cash_t0": cash}
        options, notes = [], []
        try:
            terms = sorted(self.broker.repo_terms("ARS"), key=lambda t: t["days"])[:MAX_TERMS]
        except (IOLApiError, AttributeError) as exc:
            terms = []
            notes.append(f"Cauciones no disponibles: {exc}")
        for term in terms:
            try:
                book = self.broker.repo_quotes(term["term_id"], "ARS")
            except IOLApiError:
                book = []
            top = book[0] if book else {}
            # Al colocar a mercado se toma la tasa que piden los tomadores; si no hay, la de colocadores.
            tna = top.get("ask") or top.get("bid") or None
            depth = top.get("ask_amount") if top.get("ask") else top.get("bid_amount")
            days = term["days"]
            options.append({
                "id": f"caucion-{term['term_id']}", "kind": "caucion", "term_id": term["term_id"],
                "name": f"Caución colocadora a {days} {_days_word(days)}", "days": days,
                "tna": round(tna, 2) if tna else None, "min": term["min"] or 0.0, "max": term["max"] or None,
                "due_date": term["due_date"], "depth_ars": depth or None,
                "source": "iol" if tna else "sin_tasa",
                "note": "Tasa de la primera punta del libro de IOL, antes de comisiones." if tna
                        else "IOL no muestra puntas para este plazo ahora (¿mercado cerrado?)."})
        for fund in self._funds():
            options.append({
                "id": f"fci-{fund['symbol']}", "kind": "fci", "symbol": fund["symbol"], "name": fund["name"],
                "days": 1, "tna": fund.get("tna_referencia"), "min": fund.get("min", 1), "max": None,
                "due_date": None, "depth_ars": None, "source": "referencia",
                "note": f"TNA de referencia del {fund.get('fecha_referencia', '')}: IOL no publica el rendimiento "
                        f"de los fondos por API. Rescate {fund.get('rescate', 'según el fondo')}."})
        result = {"options": options, "notes": notes, "orders_enabled": self.allow_orders,
                  "updated_at": datetime.now().strftime("%H:%M:%S")}
        state["cache"], state["cache_ts"] = result, time.time()
        return {**result, "cash_t0": cash}

    # ------------------------------------------------------------------ propuesta
    def idle_propose(self, body):
        from engine import EngineError
        option_id = str(body.get("option_id") or "")
        amount = round(float(body.get("amount") or 0), 2)
        if amount <= 0:
            raise EngineError("Poné un monto mayor a cero.")
        data = self.idle_options()
        option = next((o for o in data["options"] if o["id"] == option_id), None)
        if not option:
            raise EngineError("Esa opción no existe. Actualizá la lista.", 404)
        checks, fees = [], 0.0
        if amount > data["cash_t0"] + 0.01:
            checks.append({"level": "red", "title": "Saldo", "detail": "El monto supera tu disponible en pesos (T0)."})
        if option["min"] and amount < option["min"]:
            checks.append({"level": "red", "title": "Mínimo", "detail": f"El mínimo es ARS {option['min']:,.0f}."})
        if option["max"] and amount > option["max"]:
            checks.append({"level": "red", "title": "Máximo", "detail": f"El máximo es ARS {option['max']:,.0f}."})
        if option["kind"] == "caucion":
            if not option["tna"]:
                checks.append({"level": "red", "title": "Sin tasa", "detail": option["note"]})
            elif option["depth_ars"] and amount > option["depth_ars"]:
                checks.append({"level": "yellow", "title": "Liquidez",
                               "detail": "La primera punta no cubre todo el monto: parte puede salir a otra tasa."})
            try:
                fees = self.broker.repo_estimate(option["term_id"], amount, None, "ARS")["fees"]
            except IOLApiError as exc:
                checks.append({"level": "yellow", "title": "Comisión", "detail": f"No se pudo estimar: {exc}"})
        else:
            try:
                check = self.broker.fund_validate(option["symbol"], amount)
                if not check["valid"]:
                    checks.append({"level": "red", "title": "IOL", "detail": "; ".join(check["messages"]) or "Rechazado"})
            except IOLApiError as exc:
                checks.append({"level": "yellow", "title": "Validación", "detail": f"IOL no validó: {exc}"})
        if not self.allow_orders:
            checks.append({"level": "red", "title": "Órdenes desactivadas",
                           "detail": "Habilitalas con IOL_ALLOW_ORDERS=1."})
        tna = option["tna"] or 0.0
        gross = amount * tna / 100 * option["days"] / 365
        net = gross - fees
        month = amount * tna / 100 * 30 / 365
        proposal = {"proposal_id": "iq-" + uuid.uuid4().hex[:10], "option": option, "amount": amount,
                    "fees_ars": round(fees, 2), "interest_gross_ars": round(gross, 2),
                    "interest_net_ars": round(net, 2), "month_gross_ars": round(month, 2),
                    "tna_net": round(net / amount * 365 / option["days"] * 100, 2) if amount else 0.0,
                    "checks": checks, "expires_in_s": IDLE_TTL_S,
                    "can_execute": self.allow_orders and not any(c["level"] == "red" for c in checks)}
        with self.lock:
            proposals = self._idle_state()["proposals"]
            for pid in [p for p, v in proposals.items() if time.time() > v["expires_at"] + 600]:
                del proposals[pid]
            proposals[proposal["proposal_id"]] = {**proposal, "expires_at": time.time() + IDLE_TTL_S, "result": None}
        return proposal

    # ------------------------------------------------------------------ ejecución
    def idle_execute(self, body):
        from engine import EngineError
        with self.lock:
            proposal = self._idle_state()["proposals"].get(str(body.get("proposal_id") or ""))
            if not proposal:
                raise EngineError("Esa propuesta no existe.", 404)
            if proposal["result"] is not None:
                return proposal["result"]   # doble toque: no manda dos veces
            if time.time() > proposal["expires_at"]:
                raise EngineError("La propuesta venció: pedí una nueva.", 409)
            if body.get("acknowledged") is not True:
                raise EngineError("Falta confirmar que leíste el detalle.")
            if not self.allow_orders:
                raise EngineError("El envío de órdenes está desactivado (IOL_ALLOW_ORDERS=1).", 403)
            if not proposal["can_execute"]:
                raise EngineError("Esta propuesta no se puede ejecutar.", 409)
            proposal["result"] = {"status": "executing"}
        option, amount = proposal["option"], proposal["amount"]
        try:
            if option["kind"] == "caucion":
                ref = self.broker.place_repo(option["term_id"], amount, None, "ARS")
            else:
                ref = self.broker.fund_subscribe(option["symbol"], amount)
        except Exception:
            with self.lock:
                proposal["result"] = None
            raise
        result = {"status": "sent", "kind": option["kind"], "reference": ref, "amount": amount,
                  "option": option["name"], "sent_at": datetime.now().strftime("%H:%M:%S")}
        with self.lock:
            proposal["result"] = result
            self._idle_state()["cache"] = None
        return result
