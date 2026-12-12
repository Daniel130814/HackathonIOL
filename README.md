# Brújula · IOL Copiloto

**Equipo Natus Vincere** · HackaIOL 2026 (ITBA IEEE Computer Society × IOL Inversiones)

Un copiloto de inversión para el cliente común de IOL: te ayuda a invertir bien todos los meses, hace las cuentas por vos y te frena antes de equivocarte, sin ejecutar nada sin tu confirmación.

## El problema

Mucha gente deposita plata en su cuenta de inversión todos los meses y no sabe qué comprar. Deja la plata quieta el viernes y el lunes compra lo que más subió. Las opciones que existen son bots que operan solos, en los que nadie confía con su plata, o terminales profesionales que abruman.

## Qué hace

- **Aporte mensual guiado (Smart DCA):** elegís cuánto invertir y cómo repartirlo, y el copiloto lo convierte en órdenes de unidades enteras sin pasarse del presupuesto.
- **Plata quieta a rendir:** el vuelto o el efectivo sin usar va a caución o a un FCI (por ejemplo IOLCAMA), así nada queda parado.
- **Análisis de riesgo antes de aprobar:** concentración, plazos de liquidación y costo de operar, con una pregunta de control basada en datos reales.
- **Validar, confirmar y recién después ejecutar:** ninguna operación sale sin aprobación explícita de la persona.

## Arquitectura

```
App iOS (Swift / SwiftUI)  ──HTTP──▶  Backend Python (copilot_api.py)  ──▶  MCP de IOL
   Brujula/                              Backend/                           (simulador del evento
                                                                             o mock local)
```

| Carpeta | Contenido |
| --- | --- |
| `Brujula/` | App iOS: Inicio, Invertir, Copiloto y Mi perfil |
| `Backend/copilot_api.py` | API local que arma planes, reparte el aporte y valida |
| `Backend/iol_gateway.py` | Cliente del MCP de IOL, con una lista blanca de herramientas |
| `Backend/iol_mock_mcp.py` | MCP simulado con una cuenta ficticia, para probar sin credenciales |
| `Backend/data/` | Catálogo de instrumentos, cierres del BCBA y feriados |
| `Backend/tests/` | Tests del backend |

## Cómo correrlo

Requiere Python 3.11 o superior.

```sh
# Backend en modo simulado (sin credenciales)
IOL_MCP_MODE=mock python3 -B Backend/copilot_api.py

# Tests
cd Backend && python3 -B -m unittest discover -s tests -v
```

El backend escucha en `http://127.0.0.1:8766`. La app iOS se abre con `Brujula.xcodeproj` en Xcode (requiere macOS) y se ejecuta en el simulador de iPhone.

Más detalle sobre la API, los datos y el modo conectado a IOL en [`Backend/README.md`](Backend/README.md).

## Aviso

Proyecto de hackathon con fines demostrativos. No es una recomendación de inversión.
