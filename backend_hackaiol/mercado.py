"""Qué se movió: los activos del universo ordenados por variación del día y desde la última noticia.

Lee una cotización por activo en segundo plano, solo cuando alguien mira el panel y el último
escaneo tiene más de 45 s. Cada lectura también actualiza el caché del motor y revisa los stops.
"""
import json
import threading
import time
from datetime import datetime

import config
from iol_api import IOLApiError

MOVERS_TTL_S = 45
KINDS = (("acciones", "acción"), ("cedears", "cedear"), ("bonos", "bono"))


class MarketMixin:
    """Se mezcla con Engine: usa broker, cache, events, refresh_quote y check_stops."""

    def _movers_init(self):
        path = self.data_dir / "universo.json"
        if not path.exists():
            path = config.DATA_DIR / "universo.json"
        data = json.loads(path.read_text(encoding="utf-8"))
        self.kind_of, universe = {}, []
        for key, kind in KINDS:
            for symbol in data.get(key) or []:
                self.kind_of.setdefault(symbol, kind)
        for symbol in list(self.kind_of) + self.play_symbols() + [p["ars"] for p in self.arb_pairs]:
            if symbol not in universe and symbol not in self.usd_symbols:
                universe.append(symbol)
        self.universe = universe
        self._mv_lock = threading.Lock()
        self._mv_done = threading.Event()
        self._mv_done.set()
        self._mv_cache, self._mv_ts, self._mv_scanning = None, 0.0, False
        self._mv_missing = {}

    def movers(self, force=False):
        """Devuelve el último escaneo y lanza otro en segundo plano si está viejo. Con force=True
        (o si todavía no hay ninguno) espera a que termine."""
        start = False
        with self._mv_lock:
            stale = self._mv_cache is None or time.time() - self._mv_ts > MOVERS_TTL_S
            if (force or stale) and not self._mv_scanning:
                self._mv_scanning, start = True, True
                self._mv_done.clear()
        if start:
            threading.Thread(target=self._mv_scan_safe, name="movers", daemon=True).start()
        if force or self._mv_cache is None:
            self._mv_done.wait(config.ARB_SCAN_TIMEOUT_S + 30)
        with self._mv_lock:
            data = dict(self._mv_cache) if self._mv_cache else {
                "updated_at": None, "event": None, "losers": [], "gainers": [], "rows": [],
                "notes": ["Todavía no hay escaneo."]}
            data["scanning"] = self._mv_scanning
            data["age_s"] = round(time.time() - self._mv_ts) if self._mv_cache else None
        return data

    def _mv_scan_safe(self):
        try:
            self._mv_scan()
        except Exception as exc:   # el panel no tumba el servidor; el error queda a la vista
            self.last_error = f"Qué se movió: {exc}"
        finally:
            with self._mv_lock:
                self._mv_scanning = False
            self._mv_done.set()

    def _mv_scan(self):
        known = getattr(self.broker, "last", None)   # el broker simulado solo tiene algunas especies
        with self.lock:
            events = sorted(self.events.values(), key=lambda e: e["created_at"])
        event = events[-1] if events else None
        snapshot = (event or {}).get("snapshot") or {}
        rows, now = [], time.time()
        for symbol in self.universe:
            if (known is not None and symbol not in known) or self._mv_missing.get(symbol, 0) > now:
                continue
            try:
                quote = self.refresh_quote(symbol)
                self.check_stops(symbol)
            except IOLApiError:
                self._mv_missing[symbol] = now + 300
                continue
            if self.broker.mode != "mock":
                time.sleep(config.ARB_READ_GAP_S)
            if not quote["last"]:
                continue
            snap = snapshot.get(symbol)
            live = self.broker.mode == "mock" or not config.DATE_GUARD or self._stamp_today(quote["updated"])
            rows.append({"symbol": symbol, "kind": self.kind_of.get(symbol, "bono" if symbol in config.KNOWN_BONDS else "acción"),
                         "last": quote["last"], "previous_close": quote["previous_close"],
                         "day_change_pct": round(quote["day_change_pct"], 2),
                         "since_event_pct": round((quote["last"] / snap["last"] - 1) * 100, 2)
                         if snap and snap.get("last") else None,
                         "live": live, "updated": quote["updated"]})
        rows.sort(key=lambda r: r["day_change_pct"])
        fresh = [r for r in rows if r["live"]]
        notes = ["Lo que más bajó puede rebotar o seguir cayendo: si comprás, dejá el stop puesto.",
                 "Lo que ya sube 4% o más en el día lo frena el freno al FOMO de las jugadas."]
        if rows and not fresh:
            notes.insert(0, "Ninguna cotización es de hoy: esta cuenta todavía no ve el simulador.")
        result = {"updated_at": datetime.now().strftime("%H:%M:%S"),
                  "event": {"headline": event["headline"], "created_at": event["created_at"]} if event else None,
                  "losers": [r for r in fresh if r["day_change_pct"] < 0][:10],
                  "gainers": [r for r in reversed(fresh) if r["day_change_pct"] > 0][:10],
                  "rows": rows, "notes": notes}
        with self._mv_lock:
            self._mv_cache, self._mv_ts = result, time.time()
        return result
