"""Diagnóstico de solo lectura. No manda órdenes.

Revisa las credenciales, el saldo, si las puntas son de hoy y el radar de dólar implícito. Como hoy
es sábado, puntas de hoy quieren decir que es el simulador.
Correr: python check_api.py  (con IOL_USERNAME e IOL_PASSWORD en el entorno)
"""
import os
import sys
from datetime import date

import config
from engine import Engine
from iol_api import IOLApi, IOLApiError


def fmt(value):
    return "-" if value is None else f"{value:,.2f}"


def main():
    live_any = False
    try:
        api = IOLApi(config.API_URL, os.getenv("IOL_USERNAME", ""), os.getenv("IOL_PASSWORD", ""))
        print("API:", api.health())
        balances = api.balances()
        print(f"Efectivo ARS T0: {fmt(balances['ARS']['t0'])} | total: {fmt(balances['ARS']['total'])} | "
              f"USD: {fmt(balances['USD']['total'])}")
        positions = api.positions()
        print(f"Posiciones: {len(positions)} -> " + ", ".join(f"{p['symbol']} {p['quantity']:g}" for p in positions[:12]))
        today = date.today()
        marks = (today.isoformat(), today.strftime("%d/%m/%Y"))
        for symbol in ("GGAL", "YPFD", "AL30", "AL30D"):
            for term in ("T0", "T1"):
                quote, book = api.quote(symbol, term), api.depth(symbol, term)
                stamp = f"{book['updated']} {quote['updated']}"
                live = bool(book["bids"] or book["asks"]) and any(m in stamp for m in marks)
                live_any = live_any or live
                print(f"{symbol:6} {term}: último {fmt(quote['last']):>12} | puntas {len(book['bids'])}/{len(book['asks'])} | "
                      f"actualizado {quote['updated'] or book['updated'] or '-'} | {'EN VIVO HOY' if live else 'sin puntas de hoy'}")

        print("\nRadar de dólar implícito (solo lectura, tarda unos segundos):")
        radar = Engine(api, allow_orders=False).radar(force=True)
        for row in radar["rows"]:
            if row["status"] == "ok":
                print(f"  {row['id']:5} te cuesta el dólar {fmt(row['buy_usd']):>10} | te pagan {fmt(row['sell_usd']):>10} | "
                      f"hay para US$ {fmt(row['depth_buy_usd'])}")
            else:
                print(f"  {row['id']:5} {row['status']}: {row['reason']}")
        if radar["mep_ref"]:
            print(f"  MEP de referencia: {fmt(radar['mep_ref'])}")
        if radar["opportunities"]:
            best = radar["opportunities"][0]
            print(f"  Mejor rulo: {best['buy_via']} -> {best['sell_via']}, {best['gross_pct']:+.2f}% bruto, "
                  f"{best['net_pct']:+.2f}% neto ({'RENTABLE' if best['profitable'] else 'no rentable'})")
    except IOLApiError as exc:
        print("Error:", exc)
        sys.exit(1)
    if live_any:
        print("\nHay puntas de hoy: un sábado, eso es el simulador. Si la organización lo confirma, "
              "habilitá las órdenes con IOL_ALLOW_ORDERS=1.")
    else:
        print("\nNo hay puntas de hoy: esta cuenta todavía no ve el simulador. No habilites órdenes.")


if __name__ == "__main__":
    main()
