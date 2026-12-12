"""Tests del motor contra el broker simulado. Correr: python -m unittest discover -s tests -v"""
import json
import shutil
import sys
import tempfile
import unittest
from datetime import date, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from engine import Engine, EngineError, round_down, round_up  # noqa: E402
from iol_api import IOLApiError  # noqa: E402
from mock_broker import PRICES, MockBroker  # noqa: E402


class Base(unittest.TestCase):
    cash = 1_000_000.0

    def setUp(self):
        import config
        config.CROSS_SPECIES = True   # el broker simulado sí deja cruzar especies
        self.tmp = tempfile.mkdtemp()
        shutil.copy(ROOT / "data" / "playbook.json", self.tmp)
        self.broker = MockBroker(cash_ars=self.cash)
        self.engine = Engine(self.broker, data_dir=self.tmp)
        self.engine.follow_seconds = 0
        self.engine.follow_every = 0
        self.engine.prime()

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def propose(self, play_id, size=20, event=None, **extra):
        return self.engine.propose({"play_id": play_id, "size_pct": size, "event_id": event, **extra})

    def execute(self, proposal, **extra):
        body = {"proposal_id": proposal["proposal_id"], "acknowledged": True, "stop_pct": 3, "take_pct": 5}
        return self.engine.execute({**body, **extra})

    def active(self, symbol=None, kind=None):
        return [p for p in self.engine.protections.values() if p["active"]
                and (symbol is None or p["symbol"] == symbol) and (kind is None or p["type"] == kind)]

    def by_symbol(self, proposal):
        return {o["symbol"]: o for o in proposal["orders"]}


class PlaybookTest(Base):
    def test_pesos_y_simbolos(self):
        for play in self.engine.plays.values():
            assets = play.get("assets") or []
            if assets:
                self.assertEqual(sum(a["weight"] for a in assets), 100, play["id"])
            for asset in assets:
                self.assertIn(asset["symbol"], PRICES, play["id"])

    def test_redondeo_grueso(self):
        self.assertEqual(round_down(4765.31), 4765.0)
        self.assertEqual(round_up(31184.2), 31200.0)
        self.assertEqual(round_down(870.4), 870.0)


class FlujoTest(Base):
    def test_jugada_completa_con_take_profit(self):
        event = self.engine.new_event({"headline": "Suba del petróleo"})
        proposal = self.propose("petroleo_sube", 20, event["event_id"])
        self.assertTrue(proposal["can_execute"])
        self.assertLessEqual(sum(o["amount_ars"] for o in proposal["orders"]), proposal["budget_ars"])
        result = self.execute(proposal)
        filled = [o for o in result["orders"] if o["status"] == "filled"]
        self.assertEqual(len(filled), 4)
        for order in filled:
            self.assertEqual(order["stop"], "ok")
            self.assertEqual(order["take"], "ok")
        self.assertEqual(len(self.active(kind="take_profit")), 4)
        self.engine.shock({"symbols": ["YPFD", "VIST", "PAMP", "TGSU2"], "pct": 6})
        overview = self.engine.overview()
        run = next(r for r in overview["runs"] if r["run_id"] == result["run_id"])
        self.assertEqual(run["status"], "closed")
        self.assertGreater(run["pnl_net_ars"], 0)
        self.assertEqual(self.active(), [])
        log = (Path(self.tmp) / "event_log.jsonl").read_text(encoding="utf-8").strip().splitlines()
        self.assertTrue(log and json.loads(log[-1])["run_id"])

    def test_doble_toque_no_duplica(self):
        proposal = self.propose("bancos_suben", 10)
        first = self.execute(proposal)
        orders = len(self.broker.orders)
        second = self.execute(proposal)
        self.assertEqual(first, second)
        self.assertEqual(len(self.broker.orders), orders)

    def test_cierre_borra_protecciones_antes_de_vender(self):
        result = self.execute(self.propose("petroleo_sube", 10))
        takes = [p["order_id"] for p in self.active(kind="take_profit")]
        closed = self.engine.close_run({"run_id": result["run_id"]})
        self.assertEqual(closed["status"], "closed")
        self.assertTrue(all(self.broker.orders[t]["status"] == "cancelled" for t in takes))
        self.assertEqual(self.active(), [])
        sells = [o for o in closed["orders"] if o["role"] == "close"]
        self.assertTrue(sells and all(o["status"] == "filled" for o in sells))
        self.assertEqual(self.broker.holdings["YPFD"]["qty"], 100)   # la tenencia previa queda intacta

    def test_stop_loss_vende_y_cancela_el_take(self):
        result = self.execute(self.propose("bancos_suben", 10))
        bought = next(o for o in result["orders"] if o["symbol"] == "GGAL")["filled_quantity"]
        take = self.active("GGAL", "take_profit")[0]["order_id"]
        self.engine.shock({"symbols": ["GGAL"], "pct": -4})
        self.assertEqual(self.broker.orders[take]["status"], "cancelled")
        self.assertEqual(self.active("GGAL"), [])
        self.assertEqual(self.broker.holdings["GGAL"]["qty"], 200)
        run = self.engine.runs[result["run_id"]]
        stop = next(o for o in run["orders"] if o["role"] == "stop")
        self.assertEqual(stop["filled_quantity"], bought)


class FrenoTest(Base):
    def test_llegaste_tarde_desde_la_noticia(self):
        event = self.engine.new_event({"headline": "x"})
        self.engine.shock({"symbols": ["YPFD"], "pct": 2.5})
        orders = self.by_symbol(self.propose("petroleo_sube", 20, event["event_id"]))
        self.assertEqual(orders["YPFD"]["status"], "late")
        self.assertIn("desde la noticia", orders["YPFD"]["reason"])
        self.assertEqual(orders["VIST"]["status"], "ok")

    def test_llegaste_tarde_en_el_dia(self):
        self.engine.shock({"symbols": ["VIST"], "pct": 4.5})
        event = self.engine.new_event({"headline": "noticia registrada tarde"})
        orders = self.by_symbol(self.propose("petroleo_sube", 20, event["event_id"]))
        self.assertEqual(orders["VIST"]["status"], "late")
        self.assertIn("en el día", orders["VIST"]["reason"])

    def test_mas_peso_a_los_rezagados(self):
        event = self.engine.new_event({"headline": "x"})
        self.engine.shock({"symbols": ["YPFD"], "pct": 1.5})
        orders = self.by_symbol(self.propose("petroleo_sube", 20, event["event_id"]))
        self.assertIn("Rezagado", orders["PAMP"]["reason"])
        self.assertNotIn("Rezagado", orders["YPFD"]["reason"])

    def test_bonos_en_vn(self):
        orders = self.by_symbol(self.propose("riesgo_pais_baja", 20))
        al30 = orders["AL30"]
        self.assertGreater(al30["quantity"], 100)
        self.assertAlmostEqual(al30["amount_ars"], al30["quantity"] * al30["limit_price"] / 100, places=1)


class PresupuestoTest(Base):
    cash = 40_000.0

    def test_topeado_por_efectivo_y_no_alcanza(self):
        proposal = self.propose("petroleo_sube", 30)
        self.assertLessEqual(proposal["budget_ars"], 40_000.0)
        self.assertTrue(any(c["title"] == "Presupuesto topeado" for c in proposal["checks"]))
        orders = self.by_symbol(proposal)
        self.assertEqual(orders["VIST"]["status"], "skipped")
        self.assertEqual(orders["VIST"]["reason"], "No alcanza para 1 unidad")
        self.assertLessEqual(sum(o["amount_ars"] for o in proposal["orders"]), proposal["budget_ars"])


class TerminalTest(Base):
    def test_venta_manual_desprotege_y_repone(self):
        result = self.execute(self.propose("bancos_suben", 10))
        bought = next(o for o in result["orders"] if o["symbol"] == "GGAL")["filled_quantity"]
        proposal = self.engine.propose({"play_id": "manual", "symbol": "GGAL", "side": "sell", "quantity": 50})
        self.execute(proposal)
        self.assertEqual(self.broker.holdings["GGAL"]["qty"], 200 + bought - 50)
        stops = self.active("GGAL", "stop_loss")
        takes = self.active("GGAL", "take_profit")
        self.assertEqual(len(stops), 1)
        self.assertEqual(len(takes), 1)
        self.assertLessEqual(stops[0]["quantity"], bought)

    def test_vender_todo_vende_cada_tenencia_y_cierra_las_jugadas(self):
        self.execute(self.propose("bancos_suben", 10))   # deja una jugada abierta con stop y take
        proposal = self.engine.propose({"play_id": "sell_all"})
        self.assertTrue(proposal["can_execute"])
        self.assertTrue(all(o["side"] == "sell" for o in proposal["orders"]))
        ok = [o["symbol"] for o in proposal["orders"] if o["status"] == "ok"]
        self.assertIn("GGAL", ok)
        result = self.execute(proposal)
        self.assertEqual(result["status"], "closed")
        for symbol in ok:
            self.assertEqual(self.broker.holdings[symbol]["qty"], 0, symbol)
        self.assertEqual(self.active("GGAL", "stop_loss"), [])
        self.assertEqual(self.active("GGAL", "take_profit"), [])
        still_open = [r for r in self.engine.runs.values() if r["status"] == "open" and r["kind"] != "protect"]
        self.assertEqual(still_open, [])

    def test_venta_manual_topeada_en_la_tenencia(self):
        proposal = self.engine.propose({"play_id": "manual", "symbol": "SPY", "side": "sell", "quantity": 999})
        self.assertEqual(proposal["orders"][0]["quantity"], 20)

    def test_compra_manual_con_aviso_fomo(self):
        self.engine.shock({"symbols": ["MELI"], "pct": 5})
        proposal = self.engine.propose({"play_id": "manual", "symbol": "MELI", "side": "buy", "amount_ars": 60000})
        self.assertTrue(any(c["title"] == "FOMO" for c in proposal["checks"]))
        self.assertEqual(proposal["orders"][0]["status"], "ok")

    def test_cancelar_libera_efectivo(self):
        before = self.broker.balances()["ARS"]["t0"]
        order_id = self.broker.place_order("GGAL", "buy", 10, 4000.0, "T0")   # queda pendiente
        self.assertLess(self.broker.balances()["ARS"]["t0"], before)
        self.engine.cancel({"order_id": order_id})
        self.assertAlmostEqual(self.broker.balances()["ARS"]["t0"], before, places=2)

    def test_cruce_con_orden_propia(self):
        ops = [{"symbol": "GGAL", "status": "pending", "side": "sell", "limit_price": 5000.0}]
        self.assertTrue(Engine._would_cross(ops, "GGAL", "buy", 5000.0))
        self.assertFalse(Engine._would_cross(ops, "GGAL", "buy", 4990.0))
        self.assertFalse(Engine._would_cross(ops, "YPFD", "buy", 9999.0))

    def test_overview(self):
        overview = self.engine.overview()
        self.assertEqual(overview["mode"], "mock")
        self.assertIn("t0", overview["cash"])
        self.assertTrue(overview["usd_valued_at_mep"])
        self.assertEqual({p["symbol"] for p in overview["positions"]}, {"GGAL", "YPFD", "SPY"})


class JugadasEspecialesTest(Base):
    def test_rebote_escalonado(self):
        proposal = self.propose("rebote_panico", 20)
        rungs = [o for o in proposal["orders"] if o["symbol"] == "GGAL"]
        self.assertEqual(len(rungs), 2)
        self.assertTrue(all(o["limit_price"] < PRICES["GGAL"] for o in rungs))
        result = self.execute(proposal)
        self.assertTrue(all(o["status"] == "sent" for o in result["orders"]))   # quedan esperando abajo
        self.engine.shock({"symbols": ["GGAL"], "pct": -3})
        self.engine.overview()
        run = self.engine.runs[result["run_id"]]
        ggal = [o for o in run["orders"] if o["symbol"] == "GGAL" and o["role"] == "rung"]
        self.assertEqual(sorted(o["status"] for o in ggal), ["cancelled", "filled"])
        self.assertEqual(len(self.active("GGAL", "take_profit")), 1)
        self.assertEqual(len(self.active("GGAL", "stop_loss")), 1)

    def test_proteger_cartera(self):
        proposal = self.propose("proteger_cartera")
        self.assertEqual({o["symbol"] for o in proposal["orders"]}, {"GGAL", "YPFD", "SPY"})
        self.execute(proposal)
        self.assertEqual(len(self.active(kind="stop_loss")), 3)
        self.assertEqual(self.propose("proteger_cartera")["orders"], [])

    def test_baja_mercado_cierra_y_compra_refugio(self):
        first = self.execute(self.propose("tech_eeuu_sube", 10))
        proposal = self.propose("baja_mercado", 10)
        self.assertEqual(proposal["close_runs"], [first["run_id"]])
        result = self.execute(proposal)
        self.assertEqual(self.engine.runs[first["run_id"]]["status"], "closed")
        self.assertTrue(any(o["symbol"] == "GLD" and o["status"] == "filled" for o in result["orders"]))


class ArbitrajeTest(Base):
    def radar(self):
        return self.engine.radar(force=True)

    def fx(self, mode, **extra):
        return self.engine.propose_fx({"mode": mode, **extra})

    def test_especies_d_y_c_cotizan_cada_100_vn(self):
        from engine import factor
        self.assertEqual(factor("GD30D"), 100)
        self.assertEqual(factor("AL30C"), 100)
        self.assertEqual(factor("SPYD"), 1)
        self.assertEqual(self.engine.base("AL30D"), "AL30")
        self.assertEqual(self.engine.base("YPFD"), "YPFD")   # YPFD es la acción en pesos, no una especie D
        self.assertEqual(self.engine.currency("SPYD"), "USD")

    def test_radar_calcula_el_dolar_de_cada_puerta(self):
        radar = self.radar()
        rows = {r["id"]: r for r in radar["rows"]}
        self.assertIn("AL30", rows)
        self.assertIn("SPY", rows)
        for row in rows.values():
            self.assertEqual(row["status"], "ok")
            self.assertGreater(row["buy_usd"], row["sell_usd"])   # comprar dólares cuesta más que venderlos
        self.assertAlmostEqual(radar["mep_ref"], 1668.4, delta=2)
        self.assertEqual(radar["cheapest_buy"]["id"], "GD30")
        self.assertIsNotNone(rows["AL30"]["canje_pct"])
        self.assertFalse(radar["opportunities"][0]["profitable"])

    def test_rulo_con_ganancia_deja_la_cartera_como_estaba(self):
        self.engine.shock({"symbols": ["SPY"], "pct": 4})
        best = self.radar()["opportunities"][0]
        self.assertEqual((best["buy_via"], best["sell_via"]), ("GD30", "SPY"))
        self.assertTrue(best["profitable"])
        proposal = self.fx("rulo", amount_ars=300_000)
        self.assertTrue(proposal["can_execute"])
        self.assertEqual([o["role"] for o in proposal["orders"]], ["leg1", "leg2", "leg3", "leg4"])
        self.assertEqual([o["currency"] for o in proposal["orders"]], ["ARS", "USD", "USD", "ARS"])
        self.assertGreater(proposal["fx"]["net_ars"], 0)
        ars_before = self.broker.cash["ARS"]
        result = self.execute(proposal)
        self.assertEqual(result["status"], "closed")
        self.assertTrue(all(o["status"] == "filled" for o in result["orders"]))
        self.assertGreater(result["pnl_net_ars"], 0)
        self.assertEqual(self.broker.holdings["GD30"]["qty"], 0)
        self.assertEqual(self.broker.holdings["SPY"]["qty"], 20)   # la tenencia previa no se toca
        self.assertGreater(self.broker.cash["ARS"], ars_before - 1)
        self.assertTrue(any("vía GD30" in note for note in result["notes"]))

    def test_rulo_sin_ganancia_no_se_ejecuta(self):
        self.radar()
        proposal = self.fx("rulo", buy_via="GD30", sell_via="SPY", amount_ars=300_000)
        self.assertFalse(proposal["can_execute"])
        self.assertTrue(any(c["title"] == "Sin ganancia" for c in proposal["checks"]))
        with self.assertRaises(EngineError):
            self.execute(proposal)

    def test_comprar_dolares_por_la_puerta_mas_barata(self):
        self.radar()
        usd_before = self.broker.cash["USD"]
        proposal = self.fx("buy_usd", amount_ars=100_000)
        self.assertEqual(proposal["play"]["title"], "Comprar dólares vía GD30")
        self.assertTrue(proposal["can_execute"])
        result = self.execute(proposal)
        self.assertEqual(result["status"], "closed")
        self.assertGreater(self.broker.cash["USD"], usd_before + 50)
        self.assertEqual(self.broker.holdings["GD30"]["qty"], 0)

    def test_vender_dolares_por_la_puerta_que_mas_paga(self):
        self.radar()
        ars_before = self.broker.cash["ARS"]
        proposal = self.fx("sell_usd", amount_usd=100, sell_via="SPY")
        self.assertEqual(proposal["play"]["title"], "Vender dólares vía SPY")
        result = self.execute(proposal)
        self.assertEqual(result["status"], "closed")
        self.assertLess(self.broker.cash["USD"], 401)
        self.assertGreater(self.broker.cash["ARS"], ars_before + 150_000)
        self.assertEqual(self.broker.holdings["SPY"]["qty"], 20)

    def test_puerta_cable_paga_mas_y_avisa(self):
        radar = self.radar()
        rows = {r["id"]: r for r in radar["rows"]}
        self.assertEqual(rows["AL30C"]["kind"], "cable")
        self.assertEqual(radar["best_sell"]["id"], "AL30C")   # en la demo el cable está ~1,5% arriba del MEP
        self.assertAlmostEqual(radar["mep_ref"], 1668.4, delta=2)   # la mediana no mezcla cable
        self.assertTrue(any("dólar cable" in n for n in radar["notes"]))
        ars_before = self.broker.cash["ARS"]
        result = self.execute(self.fx("sell_usd", amount_usd=100))
        self.assertEqual(result["status"], "closed")
        self.assertEqual([o["symbol"] for o in result["orders"]], ["AL30C", "AL30"])
        self.assertGreater(self.broker.cash["ARS"], ars_before + 150_000)
        self.assertEqual(self.broker.holdings.get("AL30", {"qty": 0})["qty"], 0)

    def test_compra_manual_en_cable_y_venta_en_pesos(self):
        buy = self.execute(self.engine.propose({"play_id": "manual", "symbol": "AL30C", "side": "buy", "amount": 100}))
        bought = buy["orders"][0]["filled_quantity"]
        self.assertGreater(bought, 0)
        sell = self.execute(self.engine.propose({"play_id": "manual", "symbol": "AL30", "side": "sell"}))
        self.assertEqual(sell["orders"][0]["filled_quantity"], bought)   # el take de AL30C no traba la venta
        self.assertEqual(self.active("AL30C"), [])

    def test_pata_rechazada_queda_abierta_y_el_cierre_vende_en_pesos(self):
        self.radar()
        place = self.broker.place_order

        def reject_usd(symbol, *args):
            if symbol == "GD30D":
                raise IOLApiError("El simulador no deja vender en dólares lo comprado en pesos.")
            return place(symbol, *args)

        self.broker.place_order = reject_usd
        result = self.execute(self.fx("buy_usd", buy_via="GD30", amount_ars=100_000))
        self.assertEqual(result["status"], "open")
        self.assertIn("no deja vender", result["orders"][1]["message"])
        self.assertTrue(any("Quedó" in note for note in result["notes"]))
        self.assertGreater(self.broker.holdings["GD30"]["qty"], 0)
        closed = self.engine.close_run({"run_id": result["run_id"]})
        self.assertEqual(closed["status"], "closed")
        self.assertEqual(self.broker.holdings["GD30"]["qty"], 0)
        self.assertLess(closed["pnl_net_ars"], 0)   # deshacer cuesta las puntas y las comisiones

    def test_espera_a_que_lo_comprado_quede_disponible(self):
        import config
        self.radar()
        positions = self.broker.positions
        calls = {"n": 0}

        def late_positions():
            calls["n"] += 1
            rows = positions()
            if calls["n"] <= 2:   # las dos primeras consultas: lo recién comprado todavía no está disponible
                for row in rows:
                    if row["symbol"] == "GD30":
                        row["available"] = 0.0
            return rows

        self.broker.positions = late_positions
        saved = config.ARB_SETTLE_POLL_S
        config.ARB_SETTLE_POLL_S = 0.01
        try:
            result = self.execute(self.fx("buy_usd", buy_via="GD30", amount_ars=100_000))
        finally:
            config.ARB_SETTLE_POLL_S = saved
        self.assertEqual(result["status"], "closed")
        self.assertEqual(result["orders"][1]["status"], "filled")
        self.assertGreaterEqual(calls["n"], 3)

    def test_primera_pata_no_persigue_el_precio(self):
        self.radar()
        proposal = self.fx("buy_usd", buy_via="GD30", amount_ars=100_000)
        self.broker.last["GD30"] *= 1.01   # la punta se aleja antes de confirmar
        result = self.execute(proposal)
        self.assertEqual(result["orders"][0]["status"], "rejected")
        self.assertIn("se movió", result["orders"][0]["message"])
        self.assertEqual(result["status"], "rejected")   # no se ejecutó nada: no figura como cerrada
        self.assertEqual(self.broker.holdings.get("GD30", {"qty": 0})["qty"], 0)

    def test_orden_manual_en_dolares(self):
        proposal = self.engine.propose({"play_id": "manual", "symbol": "SPYD", "side": "buy", "amount": 50})
        order = proposal["orders"][0]
        self.assertEqual(order["currency"], "USD")
        self.assertEqual(order["status"], "ok")
        self.assertLessEqual(order["amount"], 50)
        usd_before = self.broker.cash["USD"]
        self.execute(proposal)
        self.assertLess(self.broker.cash["USD"], usd_before)
        self.assertEqual(self.broker.holdings["SPY"]["qty"], 20 + order["quantity"])

    def test_dolar_sube_avisa_la_puerta_mas_barata(self):
        self.radar()
        proposal = self.propose("dolar_sube", 10)
        self.assertTrue(any(c["title"] == "Dólar más barato" for c in proposal["checks"]))


class QueSeMovioTest(Base):
    def test_ordena_lo_que_mas_bajo_y_subio(self):
        event = self.engine.new_event({"headline": "Baja fuerte de bancos"})
        self.engine.shock({"symbols": ["GGAL"], "pct": -5})
        self.engine.shock({"symbols": ["YPFD"], "pct": 3})
        movers = self.engine.movers(force=True)
        self.assertEqual(movers["losers"][0]["symbol"], "GGAL")
        self.assertAlmostEqual(movers["losers"][0]["day_change_pct"], -5, delta=0.01)
        self.assertAlmostEqual(movers["losers"][0]["since_event_pct"], -5, delta=0.01)
        self.assertEqual(movers["gainers"][0]["symbol"], "YPFD")
        self.assertEqual(movers["event"]["headline"], event["headline"])
        self.assertNotIn("AL30D", {r["symbol"] for r in movers["rows"]})   # las especies D van en el radar
        self.assertEqual({r["kind"] for r in movers["rows"] if r["symbol"] in ("GGAL", "SPY", "AL30")},
                         {"acción", "cedear", "bono"})


class ApiParseoTest(unittest.TestCase):
    def test_bono_se_valua_cada_100_vn(self):
        from iol_api import IOLApi
        api = IOLApi("https://api.iolinversiones.com", "u", "p")
        api._call = lambda *a, **k: {"positions": [
            {"instrument": {"symbol": "GD35"}, "quantity": 800, "availability": {"quantity_available": 800},
             "cost_basis": {"average_entry_price": 112900, "total_cost": 90320000},
             "market_value": {"current_price": 112561.45}, "profit_loss": {"unrealized_pl": -3607.92}},
            {"instrument": {"symbol": "KO"}, "quantity": 21, "availability": {"quantity_available": 21},
             "cost_basis": {"average_entry_price": 32471.62, "total_cost": 681904}, "market_value": {"current_price": 32453.68},
             "profit_loss": {"unrealized_pl": -376.74}}]}
        rows = {p["symbol"]: p for p in api.positions()}
        self.assertAlmostEqual(rows["GD35"]["value_ars"], 900491.6, places=1)
        self.assertAlmostEqual(rows["GD35"]["pnl_ars"], -2708.4, places=1)
        self.assertAlmostEqual(rows["KO"]["value_ars"], 681527.28, places=2)


class VentaTrabadaTest(Base):
    def test_stop_cancela_una_venta_vieja_que_reservaba_los_titulos(self):
        result = self.execute(self.propose("bancos_suben", 10))
        bought = next(o for o in result["orders"] if o["symbol"] == "GGAL")["filled_quantity"]
        self.engine._cancel_takes(symbol="GGAL")   # como después de reiniciar: el motor no conoce la venta vieja
        old = self.broker.place_order("GGAL", "sell", 200 + bought, 9999.0, "T0")   # reserva todo GGAL
        self.engine.shock({"symbols": ["GGAL"], "pct": -4})
        self.assertEqual(self.broker.orders[old]["status"], "cancelled")
        run = self.engine.runs[result["run_id"]]
        stop = next(o for o in run["orders"] if o["role"] == "stop")
        self.assertEqual(stop["filled_quantity"], bought)


class SinCruceTest(Base):
    def test_sin_cruce_de_especies_no_hay_rulos(self):
        import config
        config.CROSS_SPECIES = False
        try:
            self.engine.shock({"symbols": ["SPY"], "pct": 4})
            radar = self.engine.radar(force=True)
            self.assertFalse(any(c["profitable"] for c in radar["opportunities"]))
            self.assertIn("no deja cruzar", radar["notes"][0])
            with self.assertRaises(EngineError):
                self.engine.propose_fx({"mode": "rulo", "amount_ars": 100_000})
        finally:
            config.CROSS_SPECIES = True


class EspeciesSeparadasTest(Base):
    def test_vender_al30_teniendo_al30c_avisa_que_especie_vender(self):
        import config
        config.CROSS_SPECIES = False
        try:
            positions = self.broker.positions
            self.broker.positions = lambda: positions() + [
                {"symbol": "AL30C", "type": "Bonos", "quantity": 19300.0, "available": 19300.0, "price": 46.6,
                 "avg_price": 46.5, "value_ars": 0.0, "pnl_ars": 0.0}]
            with self.assertRaises(EngineError) as ctx:
                self.engine.propose({"play_id": "manual", "symbol": "AL30", "side": "sell", "quantity": 200})
            self.assertIn("vendé AL30C", str(ctx.exception))
        finally:
            config.CROSS_SPECIES = True

    def test_jugada_rechazada_no_figura_como_cerrada(self):
        place = self.broker.place_order

        def reject(symbol, *args):
            raise IOLApiError("The order was not accepted (error 422)")

        self.broker.place_order = reject
        result = self.execute(self.engine.propose({"play_id": "manual", "symbol": "GGAL", "side": "buy", "amount": 50000}))
        self.broker.place_order = place
        self.assertEqual(result["status"], "rejected")


class ValuacionTest(Base):
    def test_tenencia_en_cable_se_valua_en_pesos(self):
        positions = self.broker.positions
        self.broker.positions = lambda: positions() + [
            {"symbol": "AL30C", "type": "Bonos", "quantity": 200.0, "available": 200.0, "price": 46.43,
             "avg_price": 46.43, "value_ars": 92.86, "pnl_ars": 0.0}]
        _, rows, _, mep = self.engine.account()
        al30c = next(p for p in rows if p["symbol"] == "AL30C")
        self.assertAlmostEqual(al30c["value_ars"], 200 * 46.43 / 100 * mep, places=2)
        self.assertAlmostEqual(al30c["pnl_ars"], 0.0, places=2)

    def test_compra_manual_en_cable_muestra_un_resultado_sensato(self):
        result = self.execute(self.engine.propose({"play_id": "manual", "symbol": "AL30C", "side": "buy", "amount": 100}))
        self.assertLess(abs(result["pnl_net_pct"]), 10)   # no +182.581%

    def test_venta_manual_mide_contra_el_costo(self):
        result = self.execute(self.engine.propose({"play_id": "manual", "symbol": "GGAL", "side": "sell", "quantity": 50}))
        sold = result["orders"][0]
        expected = 50 * (sold["avg_price"] - 4700.0) - 50 * sold["avg_price"] * 0.007
        self.assertAlmostEqual(result["pnl_net_ars"], expected, delta=50)


class ApiBroker(MockBroker):
    """Broker simulado que se presenta como la API real, para probar los candados."""
    mode = "api"

    def __init__(self, stamp=None, **kwargs):
        super().__init__(**kwargs)
        self.stamp = stamp

    def depth(self, symbol, term=None):
        book = super().depth(symbol, term)
        if self.stamp:
            book["updated"] = self.stamp
        return book

    def quote(self, symbol, term=None):
        quote = super().quote(symbol, term)
        if self.stamp:
            quote["updated"] = self.stamp
        return quote


class CandadosTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        shutil.copy(ROOT / "data" / "playbook.json", self.tmp)

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def test_sin_habilitar_no_ejecuta(self):
        engine = Engine(ApiBroker(), allow_orders=False, data_dir=self.tmp)
        proposal = engine.propose({"play_id": "bancos_suben", "size_pct": 10})
        self.assertFalse(proposal["can_execute"])
        self.assertTrue(any(c["level"] == "red" for c in proposal["checks"]))
        with self.assertRaises(EngineError):
            engine.execute({"proposal_id": proposal["proposal_id"], "acknowledged": True})

    def test_puntas_viejas_bloquean(self):
        yesterday = (date.today() - timedelta(days=1)).isoformat() + "T17:00:00"
        engine = Engine(ApiBroker(stamp=yesterday), allow_orders=True, data_dir=self.tmp)
        proposal = engine.propose({"play_id": "bancos_suben", "size_pct": 10})
        self.assertTrue(all(o["status"] == "blocked" for o in proposal["orders"]))
        self.assertFalse(proposal["can_execute"])

    def test_radar_ignora_puntas_viejas(self):
        yesterday = (date.today() - timedelta(days=1)).isoformat() + "T17:00:00"
        engine = Engine(ApiBroker(stamp=yesterday), allow_orders=True, data_dir=self.tmp)
        radar = engine.radar(force=True)
        self.assertTrue(radar["rows"])
        self.assertTrue(all(r["status"] == "sin_puntas_hoy" for r in radar["rows"]))
        self.assertEqual(radar["opportunities"], [])
        proposal = engine.propose_fx({"mode": "rulo", "buy_via": "GD30", "sell_via": "SPY", "amount_ars": 100_000})
        self.assertFalse(proposal["can_execute"])
        self.assertTrue(all(o["status"] == "blocked" for o in proposal["orders"]))

    def test_que_se_movio_ignora_cotizaciones_viejas(self):
        yesterday = (date.today() - timedelta(days=1)).isoformat() + "T17:00:00"
        movers = Engine(ApiBroker(stamp=yesterday), allow_orders=True, data_dir=self.tmp).movers(force=True)
        self.assertTrue(movers["rows"])
        self.assertEqual(movers["losers"], [])
        self.assertIn("no ve el simulador", movers["notes"][0])

    def test_patrimonio_inicial_sobrevive_al_reinicio(self):
        first = Engine(ApiBroker(), allow_orders=True, data_dir=self.tmp).overview()["equity_start_ars"]
        broker = ApiBroker(cash_ars=2_000_000.0)
        second = Engine(broker, allow_orders=True, data_dir=self.tmp).overview()
        self.assertEqual(second["equity_start_ars"], first)
        self.assertGreater(second["pnl_ars"], 0)


if __name__ == "__main__":
    unittest.main()


class IdleCashTests(Base):
    def test_options_list_cauciones_and_funds(self):
        data = self.engine.idle_options()
        kinds = {o["kind"] for o in data["options"]}
        self.assertEqual(kinds, {"caucion", "fci"})
        self.assertTrue(all(o["tna"] for o in data["options"]))
        self.assertEqual(data["cash_t0"], self.cash)

    def test_propose_and_execute_caucion(self):
        option = next(o for o in self.engine.idle_options()["options"] if o["kind"] == "caucion")
        p = self.engine.idle_propose({"option_id": option["id"], "amount": 100_000})
        self.assertTrue(p["can_execute"])
        self.assertGreater(p["interest_gross_ars"], 0)
        with self.assertRaises(EngineError):
            self.engine.idle_execute({"proposal_id": p["proposal_id"]})   # sin confirmar
        r = self.engine.idle_execute({"proposal_id": p["proposal_id"], "acknowledged": True})
        self.assertEqual(r["status"], "sent")
        again = self.engine.idle_execute({"proposal_id": p["proposal_id"], "acknowledged": True})
        self.assertEqual(again, r)   # no duplica
        bal = self.broker.balances()["ARS"]
        self.assertAlmostEqual(bal["t0"], self.cash - 100_000)
        self.assertAlmostEqual(bal["total"], self.cash)   # el patrimonio no baja

    def test_fund_over_cash_is_blocked(self):
        p = self.engine.idle_propose({"option_id": "fci-IOLCAMA", "amount": self.cash * 2})
        self.assertFalse(p["can_execute"])
        with self.assertRaises(EngineError):
            self.engine.idle_execute({"proposal_id": p["proposal_id"], "acknowledged": True})
