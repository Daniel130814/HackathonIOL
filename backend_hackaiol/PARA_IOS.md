# Para la app iOS: pantalla Radar de dólar

Pasale este archivo entero a Codex. Suma una pantalla nueva y tres ajustes al contrato de PROMPT_DEFINITIVO.md. No toques nada de lo que ya anda.

## Contexto

- El backend nuevo (carpeta `backend_hackaiol`) corre en la Mac en `http://localhost:8766`.
  - Lo levanta `iniciar.command`, con doble clic o con `bash iniciar.command` en Terminal.
  - Ya implementa el contrato de PROMPT_DEFINITIVO.md: overview, noticia, propuestas, ejecutar, cerrar, cancelar y protecciones.
- Lo que este backend no atiende (Aporte mensual, Plata quieta) lo reenvía al backend viejo. Ese backend corre aparte, en otra Terminal: `cd iOSiolAppDemo2/Backend && python3 copilot_api.py --port 8765 --mcp-mock`.
- Para ver la app contra datos de demo, elegí la opción 1 del lanzador. Para el simulador, la 2 o la 3.

## Ajustes al contrato existente

1. `order_id` es **String**, no número.
   - Por ejemplo: `"1001"`.
   - Lo mismo al cancelar: `POST /v1/sim/cancel {"order_id": "1001"}`.
2. Cada orden de una propuesta y de una jugada trae dos campos nuevos:
   - `currency`: `"ARS"` o `"USD"`.
   - `amount`: el monto en esa moneda.
   - Si `currency` es `"USD"`, mostrá `US$ 177,57`. Si es `"ARS"`, mostrá `ARS 296.308,93`.
3. Campos que pueden venir `null`:
   - `since_event_pct` y `day_change_pct`.
   - `fx`, en la propuesta y en el overview. En el overview es `null` hasta el primer escaneo del radar.
   - `stop` y `take`.

Reglas de siempre:
- Cualquier respuesta con status distinto de 200 trae `{"error": "texto para mostrar"}`.
- Decodificá con `convertFromSnakeCase`.
- Usá `Double` para todos los números.
- Los campos nuevos van como opcionales en los modelos de Swift.

## Endpoints nuevos

| Método | Ruta | Recibe | Devuelve |
|---|---|---|---|
| GET | `/v1/arb/radar` | nada | El último escaneo, al instante (detalle abajo). |
| POST | `/v1/arb/scan` | `{}` | Escanea en el momento y devuelve el resultado. Puede tardar hasta 15 s. |
| POST | `/v1/arb/propose` | `{"mode", "amount_ars"?, "amount_usd"?, "buy_via"?, "sell_via"?}` | Una propuesta con el mismo formato que `/v1/event/propose`, más un bloque `fx`. |

Cómo se comporta `GET /v1/arb/radar`:
- Devuelve el último escaneo al instante.
- Si ese escaneo tiene más de 20 s, el backend lanza otro en segundo plano y la respuesta trae `scanning: true`.
- La primera vez espera a que termine el escaneo, que tarda unos segundos.

`mode` puede ser:
- `"rulo"`: pesos → dólares → pesos. Lleva `amount_ars`.
- `"buy_usd"`: comprar dólares por la puerta más barata. Lleva `amount_ars`.
- `"sell_usd"`: vender dólares por la puerta que más paga. Lleva `amount_usd`; vacío vende todos los dólares disponibles.

Sin `buy_via` ni `sell_via`, el backend usa lo mejor del radar.

Después de la propuesta, todo sigue igual que con las jugadas:
- Ejecutar: `POST /v1/event/execute {"proposal_id": "...", "acknowledged": true}`. En el rulo se ignoran `stop_pct` y `take_pct`.
- El resultado es una jugada con `kind: "fx"`. Aparece en `runs` del overview.
- Si una orden no se ejecutó y quedó un bono o CEDEAR en cartera, la jugada queda con `status: "open"`. Para venderlo en pesos: `POST /v1/event/close {"run_id": "..."}`.

## Pantalla Radar (nueva pestaña)

1. **Encabezado:**
   - Muestra "MEP de referencia 1.668,42 · 13:44:04" (`mep_ref` y `updated_at`).
   - Tiene un botón **Escanear**, que llama a `POST /v1/arb/scan`.
   - Pull to refresh llama a `GET /v1/arb/radar`. Mientras la pantalla está visible, repetí esa llamada cada 10 s.
   - Con `scanning: true`, mostrá "actualizando..." en el encabezado.
2. **Tarjeta de oportunidad**, armada con `opportunities[0]`:
   - Si `profitable` es `true`: "Rulo disponible: comprás dólares vía GD30 a 1.668,73 y los vendés vía SPY a 1.735,18. +3,98% bruto, +0,91% neto. Hay puntas para US$ 12.370." Abajo van un campo de monto en ARS (100.000 por defecto) y el botón **Armar rulo**.
   - Si `profitable` es `false`: "Sin rulo rentable ahora", con los textos de `notes` en gris.
3. **Lista de puertas**, armada con `rows`:
   - Cada fila muestra:
     - `id` en negrita y `ars_symbol / usd_symbol` en gris.
     - "Te cuesta el dólar": `buy_usd`.
     - "Te pagan el dólar": `sell_usd`.
     - "vs MEP": `vs_mep_pct`.
     - "Hay para US$": `depth_buy_usd`.
   - Marcá en verde la puerta `cheapest_buy.id` ("la más barata") y la puerta `best_sell.id` ("la que más paga").
   - Las filas con `status` distinto de `"ok"` van en gris y muestran `reason`.
4. **Dos botones abajo:**
   - **Comprar dólares**: `mode` `"buy_usd"` con el monto en ARS.
   - **Vender dólares**: `mode` `"sell_usd"` con un monto en US$. Vacío vende todos.
5. **Propuesta:** reusá la vista de propuesta de las jugadas.
   - Título: `play.title`.
   - Muestra `checks`, las filas de `orders` (con `currency`) y el toggle "Leí el análisis y quiero ejecutar".
   - El botón dice **Ejecutar órdenes**.
   - Si viene `fx`, mostrá arriba "Ganancia estimada ARS 3.240,97 (+1,09%)", con `fx.net_ars` y `fx.net_pct`.
   - Mientras haya un check `red`, el botón queda desactivado. `can_execute` ya lo refleja.
6. **Resultado:** mostralo en Jugadas como cualquier otra jugada.
   - Si `kind` es `"fx"` y `status` es `"open"`, el botón dice **Vender lo que quedó en pesos**.
   - Mostrá las `notes`. Dicen a qué dólar compraste y vendiste, y el vuelto en dólares.
7. **Aviso en el Home:** si `overview.fx.best_rulo.profitable` es `true`, mostrá un aviso "Hay un rulo de +0,91% neto" que lleva a la pestaña Radar.

## Ejemplos reales (del backend en modo demo)

`GET /v1/arb/radar`, recortado a 2 filas:

```json
{
  "updated_at": "13:44:04",
  "mep_ref": 1668.42,
  "fee_per_side_pct": 0.75,
  "fee_source": "estimada",
  "cheapest_buy": {
    "id": "GD30",
    "rate": 1668.73,
    "vs_mep_pct": 0.02
  },
  "best_sell": {
    "id": "SPY",
    "rate": 1735.18,
    "vs_mep_pct": 4.0
  },
  "opportunities": [
    {
      "buy_via": "GD30",
      "sell_via": "SPY",
      "buy_rate": 1668.73,
      "sell_rate": 1735.18,
      "gross_pct": 3.98,
      "net_pct": 0.91,
      "max_usd": 12370.0,
      "profitable": true
    }
  ],
  "rows": [
    {
      "id": "GD30",
      "ars_symbol": "GD30",
      "usd_symbol": "GD30D",
      "kind": "bono",
      "status": "ok",
      "reason": "",
      "buy_usd": 1668.73,
      "sell_usd": 1655.16,
      "mid": 1661.93,
      "spread_pct": 0.82,
      "depth_buy_usd": 52690.0,
      "depth_sell_usd": 52910.0,
      "ccl": 1693.03,
      "canje_pct": 1.87,
      "vs_mep_pct": -0.39
    },
    {
      "id": "MELI",
      "ars_symbol": "MELI",
      "usd_symbol": "MELID",
      "kind": "cedear",
      "status": "ok",
      "reason": "",
      "buy_usd": 1670.54,
      "sell_usd": 1658.52,
      "mid": 1664.52,
      "spread_pct": 0.72,
      "depth_buy_usd": 12410.0,
      "depth_sell_usd": 12450.0,
      "ccl": null,
      "canje_pct": null,
      "vs_mep_pct": -0.23
    }
  ],
  "notes": [
    "Comisión usada: 0,75% por lado (estimada). Un rulo paga cuatro."
  ],
  "scanning": false,
  "age_s": 0
}
```

`POST /v1/arb/propose {"mode": "rulo", "amount_ars": 300000}`:

```json
{
  "proposal_id": "pr-7a364cef40",
  "expires_in_s": 60,
  "play": {
    "id": "rulo",
    "title": "Rulo GD30 → SPY"
  },
  "orders": [
    {
      "symbol": "GD30",
      "side": "buy",
      "quantity": 337.0,
      "limit_price": 87925.5,
      "amount_ars": 296308.93,
      "settlement_term": "T0",
      "since_event_pct": null,
      "day_change_pct": null,
      "status": "ok",
      "reason": "Comprás GD30 en pesos",
      "role": "leg1",
      "currency": "ARS",
      "amount": 296308.93
    },
    {
      "symbol": "GD30D",
      "side": "sell",
      "quantity": 337.0,
      "limit_price": 52.69,
      "amount_ars": 296261.34,
      "settlement_term": "T0",
      "since_event_pct": null,
      "day_change_pct": null,
      "status": "ok",
      "reason": "Lo vendés en dólares (GD30D)",
      "role": "leg2",
      "currency": "USD",
      "amount": 177.57
    },
    {
      "symbol": "SPYD",
      "side": "buy",
      "quantity": 14.0,
      "limit_price": 12.37,
      "amount_ars": 288936.98,
      "settlement_term": "T0",
      "since_event_pct": null,
      "day_change_pct": null,
      "status": "ok",
      "reason": "Comprás SPYD con dólares",
      "role": "leg3",
      "currency": "USD",
      "amount": 173.18
    },
    {
      "symbol": "SPY",
      "side": "sell",
      "quantity": 14.0,
      "limit_price": 21464.19,
      "amount_ars": 300498.66,
      "settlement_term": "T0",
      "since_event_pct": null,
      "day_change_pct": null,
      "status": "ok",
      "reason": "Lo vendés en pesos (SPY)",
      "role": "leg4",
      "currency": "ARS",
      "amount": 300498.66
    }
  ],
  "close_runs": [],
  "warning": "Pesos → dólares por GD30 → pesos por SPY. Cuatro órdenes límite, una por vez; cada una sale con lo que ejecutó la anterior.",
  "checks": [
    {
      "level": "green",
      "title": "Ganancia estimada",
      "detail": "ARS 3.240,97 (+1,09%) después de las cuatro comisiones. Comprás el dólar a 1.692,23 y lo vendés a 1.711,08."
    },
    {
      "level": "yellow",
      "title": "Riesgo de patas",
      "detail": "Las órdenes van una por una. Si una no se ejecuta, queda GD30 o SPY en cartera: cerrá la jugada para venderlo en pesos."
    }
  ],
  "budget_ars": 296308.93,
  "breakeven_pct": 1.5,
  "can_execute": true,
  "fx": {
    "mode": "rulo",
    "buy_via": "GD30",
    "sell_via": "SPY",
    "mep_ref": 1668.42,
    "fee_per_side": 0.0075,
    "net_ars": 3240.97,
    "net_pct": 1.09,
    "rate_buy": 1692.23,
    "rate_sell": 1711.08
  }
}
```

`POST /v1/event/execute` con esa propuesta:

```json
{
  "run_id": "run-fbabe4f3",
  "play_title": "Rulo GD30 → SPY",
  "kind": "fx",
  "headline": "",
  "status": "closed",
  "created_at": "2026-12-12T13:44:04",
  "pnl_net_ars": 3240.97,
  "pnl_net_pct": 1.09,
  "notes": [
    "Compraste dólares a 1.668,73 vía GD30 (sin comisiones).",
    "Vendiste dólares a 1.735,18 vía SPY (sin comisiones).",
    "Quedaron US$ 1,94 de vuelto: no alcanzaban para otra unidad."
  ],
  "fx": {
    "mode": "rulo",
    "buy_via": "GD30",
    "sell_via": "SPY",
    "mep_ref": 1668.42
  },
  "orders": [
    {
      "symbol": "GD30",
      "side": "buy",
      "quantity": 337.0,
      "limit_price": 87925.5,
      "settlement_term": "T0",
      "order_id": "1001",
      "status": "filled",
      "filled_quantity": 337.0,
      "avg_price": 87925.5,
      "stop": null,
      "take": null,
      "message": "",
      "role": "leg1",
      "currency": "ARS"
    },
    {
      "symbol": "GD30D",
      "side": "sell",
      "quantity": 337.0,
      "limit_price": 52.69,
      "settlement_term": "T0",
      "order_id": "1002",
      "status": "filled",
      "filled_quantity": 337.0,
      "avg_price": 52.69,
      "stop": null,
      "take": null,
      "message": "",
      "role": "leg2",
      "currency": "USD"
    },
    {
      "symbol": "SPYD",
      "side": "buy",
      "quantity": 14.0,
      "limit_price": 12.37,
      "settlement_term": "T0",
      "order_id": "1003",
      "status": "filled",
      "filled_quantity": 14.0,
      "avg_price": 12.37,
      "stop": null,
      "take": null,
      "message": "",
      "role": "leg3",
      "currency": "USD"
    },
    {
      "symbol": "SPY",
      "side": "sell",
      "quantity": 14.0,
      "limit_price": 21464.19,
      "settlement_term": "T0",
      "order_id": "1004",
      "status": "filled",
      "filled_quantity": 14.0,
      "avg_price": 21464.19,
      "stop": null,
      "take": null,
      "message": "",
      "role": "leg4",
      "currency": "ARS"
    }
  ]
}
```

Bloque `fx` de `GET /v1/sim/overview`:

```json
{
  "mep_ref": 1668.42,
  "cheapest_buy": {
    "id": "GD30",
    "rate": 1668.73,
    "vs_mep_pct": 0.02
  },
  "best_sell": {
    "id": "SPY",
    "rate": 1735.18,
    "vs_mep_pct": 4.0
  },
  "best_rulo": {
    "buy_via": "GD30",
    "sell_via": "SPY",
    "buy_rate": 1668.73,
    "sell_rate": 1735.18,
    "gross_pct": 3.98,
    "net_pct": 0.91,
    "max_usd": 12370.0,
    "profitable": true
  },
  "age_s": 0
}
```
