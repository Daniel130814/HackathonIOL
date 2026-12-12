# Brújula: backend de la terminal, el Modo Noticia y el radar de dólar (HackaIOL)

Backend local en Python que opera contra la **API REST de IOL** (`https://api.iolinversiones.com`). Durante el evento, esa API apunta al simulador. Usa solo la biblioteca estándar (Python 3.9 o más nuevo): no hay que instalar nada.

- Sirve la API para la app iOS y una **terminal web** en `http://127.0.0.1:8766`.
- Escucha solo en `127.0.0.1` y rechaza cualquier otro Host u Origin.
- Escrito el 12/12/2026, durante la HackaIOL.

## Correr

**La forma fácil:**
- Windows: doble clic en `iniciar.bat`.
- Mac: doble clic en `iniciar.command`, o `bash iniciar.command` en Terminal si macOS no lo deja abrir.

El lanzador pregunta el modo:

| Opción | Qué hace |
|---|---|
| 1. Demo | Broker simulado en memoria, sin credenciales. |
| 2. Simulador, solo mirar | Lee la cuenta. No manda órdenes. |
| 3. Simulador con órdenes | Solo cuando la organización confirmó que la cuenta está en el simulador. |

Las opciones 2 y 3 piden usuario y clave. Quedan solo en ese proceso: no se guardan en ningún archivo y se borran al cerrar. El lanzador abre el navegador solo.

**A mano, en PowerShell:**

```powershell
python server.py --abrir                 # demo
$env:IOL_USERNAME = 'usuario'; $env:IOL_PASSWORD = 'clave'   # comillas simples: la clave puede tener $
python check_api.py                      # solo lectura: saldo, puntas de hoy y radar
$env:IOL_MODE = "api"; python server.py  # mira la cuenta; las órdenes siguen desactivadas
$env:IOL_ALLOW_ORDERS = "1"; python server.py   # recién cuando la organización confirme el simulador
```

En Mac o Linux, lo mismo con `export IOL_MODE=api` y el resto de las variables.

> **Dejá la ventana del servidor abierta toda la tarde.** El stop loss lo vigila el backend, porque la API no tiene stops: si lo cerrás, los stops no saltan.

## Candados

| Candado | Qué hace |
|---|---|
| `IOL_ALLOW_ORDERS=1` | Sin esto, en modo api no sale ninguna orden. |
| Puntas de hoy | Solo se opera si el libro o la cotización tienen fecha de hoy. Un sábado eso es el simulador. Se puede apagar con `IOL_DATE_GUARD=0`. |
| Órdenes límite | Siempre límite, con precio real del libro. Las jugadas no pagan más de 1,5% sobre el último ni venden a menos de 1,5% abajo. |
| Frecuencia | Como máximo 1 orden por segundo y 4 lecturas por segundo. El vigía hace una cotización cada 2 s. |
| Orden propia | Nunca cruza una orden propia del mismo activo. |
| Doble toque | Cada propuesta es de un solo uso y vence a los 60 s. |
| Idempotencia | `X-Idempotency-Key` en cada orden, así un reintento no la duplica. |
| Estimate | Antes de cada orden, `estimate` confirma el monto y las comisiones. Si el monto no coincide con el cálculo (por ejemplo, por la unidad de precio de un bono), no se envía. |

## Qué se movió (`mercado.py`)

El primer panel de la terminal muestra los activos que más bajaron y los que más subieron en el día, con precios del simulador. También muestra cuánto se movió cada uno desde la última noticia registrada.

- Mira unos 50 activos de `data/universo.json`: acciones del panel líder, CEDEARs y bonos.
- Lee los precios en segundo plano, solo si alguien mira el panel y el último escaneo tiene más de 45 s.
- Cada lectura también revisa los stops.
- Un clic en un activo lo carga en la orden manual.

## Cómo funciona una jugada (Modo Noticia)

1. **Registrar noticia:** foto de precios de todos los activos del playbook.
2. **Elegir la jugada** (`data/playbook.json`, editable sin tocar código):
   - **Freno al FOMO:** no compra lo que ya subió 2% o más desde la noticia, ni 4% o más en el día.
   - **Rezagados:** más peso a los activos del sector que todavía no se movieron (hasta el doble).
   - **Presupuesto:** el tamaño elegido (10, 20 o 30% del patrimonio), con tope en el efectivo T0 y en 75% de exposición total.
3. **Ejecutar:**
   1. Para cada activo: `estimate` y orden límite.
   2. Seguimiento de 10 s. Lo que no se ejecutó se cancela.
   3. Para lo ejecutado:
      - **Take profit:** una venta límite que queda en el libro.
      - **Stop loss:** lo vigila el backend. Si salta, cancela el take y vende al mejor bid.
4. **Cerrar y asegurar ganancia:** cancela lo pendiente, borra las protecciones, vende y calcula la ganancia neta de comisiones.

Jugadas especiales:
- **Pescar rebote:** compras escalonadas a −2,5% y −4,5%, que se cancelan a los 15 minutos. Cuando un escalón se ejecuta, se cancela el otro y la posición queda protegida.
- **Proteger cartera:** pone un stop −3% a cada tenencia que no lo tenga.
- **Baja / Refugio:** cierra lo abierto y compra GLD, KO y WMT.
- **Dólar sube:** si el radar está fresco, avisa cuál es la puerta más barata para comprar dólares.

## Radar de dólar implícito y rulos (`arbitraje.py`)

> **En el simulador de la HackaIOL los rulos están desactivados.** Para el simulador, AL30, AL30D y AL30C son instrumentos distintos. Comprar en pesos y vender en dólares, o al revés, da error 422 (probado el 12/12 a las 14:54). El radar queda como información. Para habilitar los rulos en un mercado que sí deje cruzar especies: `IOL_CROSS_SPECIES=1`.

Cada bono y CEDEAR cotiza en pesos y en dólares MEP (la especie D: AL30D, SPYD). Cada par es una puerta para comprar o vender dólares, a su propio precio:

- **Te cuesta el dólar:** punta vendedora en pesos sobre punta compradora en dólares. Comprás en pesos y vendés la D.
- **Te pagan el dólar:** punta compradora en pesos sobre punta vendedora en dólares. Comprás la D y vendés en pesos.
- **Rulo:** si una puerta vende el dólar más barato de lo que otra lo paga, pesos → dólares → pesos gana la diferencia menos cuatro comisiones. En el simulador, las noticias mueven cada especie por su lado, y ahí aparecen esas diferencias.

Qué hace el radar:
- Escanea los pares de `data/arbitraje.json`: 9 bonos y 6 CEDEARs, editable.
  - Usa las mejores puntas en contado inmediato.
  - Calcula el MEP de referencia (la mediana) y el canje con el cable para AL30C y GD30C.
  - Arma todas las combinaciones de puertas y las ordena por ganancia neta.
- La comisión arranca en 0,75% por lado. Después usa la que devuelve el `estimate` de IOL.
- Un rulo se marca rentable desde +0,10% neto.
- Re-escanea solo si alguien lo mira y tiene más de 20 s.
- Lee con pausas cortas, para no frenar al vigía de stops.

Tres operaciones, todas con propuesta, confirmación y ejecución:

| Operación | Órdenes |
|---|---|
| Armar rulo | 1) compra A en pesos, 2) vende A en dólares, 3) compra B en dólares, 4) vende B en pesos |
| Comprar dólares por la más barata | 1) y 2) |
| Vender dólares por la que más paga | 3) y 4) |

Cómo se cuida la ejecución:
- Las órdenes van **una por una**. Cada una sale con lo que ejecutó la anterior.
- La primera no persigue el precio: si la punta se movió desde la propuesta, no se manda y no pasa nada.
- Las siguientes aceptan hasta 1% de diferencia, porque completar el rulo pesa más.
- Si una orden falla (por ejemplo, si el simulador no deja vender en dólares lo comprado en pesos), la jugada queda abierta con el título en cartera. **Vender lo que quedó en pesos** la cierra.
- Un rulo que no gana después de comisiones queda bloqueado.
- El resultado muestra a qué dólar compraste y vendiste, la ganancia neta y el vuelto en dólares.

## Endpoints

Usan los nombres del contrato de la app (snake_case). Los errores devuelven `{"error": "..."}`. El detalle para la app iOS, con ejemplos reales, está en **PARA_IOS.md**.

| Método | Ruta | Para qué |
|---|---|---|
| GET | `/health` | Modo (`mock` o `sim`) y si las órdenes están habilitadas |
| GET | `/v1/sim/overview` | Patrimonio, ganancia del día, efectivo, cartera, órdenes abiertas, protecciones, jugadas y resumen del radar (`fx`) |
| GET | `/v1/playbook` | Las 8 jugadas |
| GET | `/v1/trace` | Las últimas llamadas a IOL (método, ruta, estado y demora; sin datos) |
| POST | `/v1/event/new` | `{headline}` → `event_id` y foto de precios |
| POST | `/v1/event/propose` | `{event_id, play_id, size_pct}`. Para una orden manual: `{play_id: "manual", symbol, side, amount \| quantity, limit_price?}`. El monto va en la moneda del activo (US$ en una especie D). |
| POST | `/v1/event/execute` | `{proposal_id, acknowledged: true, stop_pct, take_pct}`. Sirve para jugadas, órdenes manuales y operaciones del radar. |
| POST | `/v1/event/close` | `{run_id}` |
| POST | `/v1/sim/cancel` | `{order_id}` |
| POST | `/v1/sim/protection/delete` | `{id}` |
| GET | `/v1/sim/movers` | Qué se movió: `losers` y `gainers` (10 cada uno), todos los activos en `rows` |
| POST | `/v1/sim/movers/scan` | Lee todos los precios en el momento |
| GET | `/v1/arb/radar` | Último escaneo del radar; si tiene más de 20 s, lanza otro en segundo plano |
| POST | `/v1/arb/scan` | Escanea en el momento |
| POST | `/v1/arb/propose` | `{mode: "rulo" \| "buy_usd" \| "sell_usd", amount_ars?, amount_usd?, buy_via?, sell_via?}` |
| POST | `/v1/dev/shock` | `{symbols, pct}`, solo en modo demo |

Notas para la app:
- `order_id` es un **string**.
- Cada orden trae `currency` (`ARS` o `USD`) y `amount`.
- Lo que no es de este backend (Aporte mensual, Plata quieta) se reenvía al backend viejo con `LEGACY_BACKEND_URL=http://127.0.0.1:8765`. El lanzador de Mac ya configura esa variable. El backend viejo se levanta aparte, en otra Terminal:

  ```bash
  cd iOSiolAppDemo2/Backend && python3 copilot_api.py --port 8765 --mcp-mock
  ```

## Front propio

Un front propio puede llamar a estos mismos endpoints de dos formas:
- **Corriendo en la misma máquina, en cualquier puerto.** Por ejemplo, `http://localhost:3000`. El backend acepta orígenes `http://localhost:*` y `http://127.0.0.1:*`, con CORS. Rechaza cualquier otro origen, y también el origen `null` de un HTML abierto suelto.
- **Copiado en `static/`.** Se abre en `http://127.0.0.1:8766/static/mi_front.html`.

Para operar a mano alcanzan tres llamadas:

```text
POST /v1/event/propose   {"play_id": "manual", "symbol": "GGAL", "side": "buy", "amount": 100000}
POST /v1/event/execute   {"proposal_id": "<el de la propuesta>", "acknowledged": true}
GET  /v1/sim/overview    -> saldo, cartera, órdenes abiertas y jugadas
```

Para cancelar: `POST /v1/sim/cancel {"order_id": "..."}`.

## Demo para el jurado (modo 1)

1. **Simular noticia:** `SPY` +4%. El precio en pesos sube, pero SPYD no se mueve.
2. **Radar:** aparece "Rulo disponible: GD30 → SPY, +3,98% bruto, +0,91% neto".
3. **Armar rulo** con ARS 300.000. La propuesta muestra las cuatro órdenes y la ganancia estimada.
4. **Ejecutar.** En Jugadas queda el rulo cerrado con su ganancia neta, a qué dólar compró y vendió, y el vuelto.

## Tests

```powershell
python -m unittest discover -s tests -v
```

Son 36 tests contra el broker simulado.

Modo Noticia y terminal:
- Jugada completa con take profit.
- Doble toque.
- Cierre.
- Stop.
- Freno al FOMO.
- Rezagados.
- Bonos en VN.
- Presupuesto.
- Venta manual con reposición de protecciones.
- Orden manual en dólares.
- Cancelación.
- Cruce con orden propia.
- Rebote.
- Proteger cartera.
- Baja / Refugio.

Qué se movió:
- Ordena lo que más bajó y lo que más subió.
- Ignora las cotizaciones que no son de hoy.

Radar:
- Dólar por puerta.
- Rulo con ganancia.
- Rulo sin ganancia bloqueado.
- Comprar y vender dólares.
- Orden rechazada y cierre en pesos.
- Primera orden que no persigue el precio.
- Aviso en Dólar sube.

Candados:
- Sin habilitar, no se ejecuta.
- Las puntas viejas bloquean jugadas y radar.
- El patrimonio inicial sobrevive al reinicio.

## Plata quieta: cauciones y fondos

- `GET /v1/idle/options`: disponible en pesos (T0) y opciones. Las cauciones traen plazo, mínimo/máximo y la TNA de la primera punta del libro de IOL (`source: "iol"`). Los fondos (`data/plata_quieta.json`, hoy IOLCAMA) traen una TNA de referencia (`source: "referencia"`), porque la API de IOL suscribe fondos pero no publica su rendimiento. Se cachea 30 s; `POST /v1/idle/refresh` fuerza la consulta.
- `POST /v1/idle/propose {"option_id": "caucion-2", "amount": 200000}`: interés bruto, comisión estimada por IOL (`/broker/repos/estimate`), neto, TNA neta y chequeos (saldo, mínimo, liquidez). Los fondos se validan con `/broker/mutual-funds/subscriptions/validate`.
- `POST /v1/idle/execute {"proposal_id": "...", "acknowledged": true}`: coloca la caución (`/broker/repos`, a mercado) o suscribe el fondo. Respeta `IOL_ALLOW_ORDERS` y no manda dos veces la misma propuesta.
