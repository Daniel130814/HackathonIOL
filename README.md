# Brújula · IOL Copiloto

**Equipo Natus Vincere · HackaIOL 2026**

App iOS en SwiftUI conectada mediante HTTP a la versión recibida como `backend_hackaiol-2`, copiada en `backend_hackaiol/`. El backend usa la API oficial de IOL con la cuenta que se ingresa en su lanzador. El conector MCP de un chat es independiente de esta conexión.

## Estructura

- `iOSfrontApp/`: proyecto Xcode, diseño y navegación de la app.
- `backend_hackaiol/`: backend proporcionado por el equipo, con sus lanzadores, terminal web y tests.
- `brujula-react/`: versión web de la app (React + Vite): Inicio, Invertir, Copiloto con el Abogado del Diablo, Mis inversiones, Mi dinero y Trading. Se publica en GitHub Pages con modo demo, y el backend la sirve en `http://127.0.0.1:8766/` con datos reales.

## Iniciar con la cuenta del equipo

1. En Terminal, desde esta carpeta, ejecutá:

   ```sh
   bash iniciar_ios.command
   ```

2. Elegí **2** para consultar. El usuario y la clave se ingresan únicamente en ese lanzador. La clave no se muestra; las credenciales no se guardan en archivos ni se envían a la app.
3. Abrí `iOSfrontApp/Brujula.xcodeproj`, seleccioná **Brujula** y un simulador de iPhone, y presioná **⌘R**.
4. Actualizá Inicio o volvé a abrir la app para cargar los datos.

El simulador y el backend deben correr en la misma Mac. El backend escucha exclusivamente en `127.0.0.1:8766`; esta configuración no permite conectar un iPhone físico ni una Mac con un backend en otra PC. Se conserva esa restricción del paquete recibido.

Para operar, la organización debe haber habilitado la cuenta del equipo en el simulador. El modo **3** del lanzador habilita las órdenes después de la confirmación local. No escribas credenciales ni números de comitente en documentos, commits o chats.

El lanzador `iniciar_ios.command` comprueba primero el puerto 8766. Si detecta un backend anterior o el modo demo, avisa antes de pedir credenciales y no detiene ningún proceso. Cerrá el servidor anterior con Ctrl+C en su Terminal y volvé a iniciarlo. Si el backend correcto ya está activo, permite usar esa sesión.

## Qué está integrado

- **Inicio y Mi dinero:** patrimonio, resultado del día, efectivo en pesos y saldo en dólares, desde `GET /v1/sim/overview`.
- **Mis inversiones:** posiciones y protecciones informadas por el backend.
- **Invertir:** precios y variaciones del universo del backend (`/v1/sim/movers`), búsqueda y favoritos. Un activo abre la revisión de una orden manual.
- **Dólar MEP simple:** Radar (`/v1/arb/radar`), escaneo, compra/venta de dólares y rulo mediante propuestas del backend.
- **Actividad:** órdenes abiertas y resultados de operaciones; cancelación individual y cierre de operaciones con confirmación. Si una operación de dólar queda incompleta, permite vender lo que quedó en pesos.
- **Copiloto → Orden manual:** símbolo y monto o cantidad en blanco → Revisar (`POST /v1/event/propose`) → análisis y confirmación → Ejecutar (`POST /v1/event/execute`).

La revisión conserva moneda, plazo, precios, cantidades, avisos y bloqueos del servidor. No permite ejecutar una propuesta vencida, con checks rojos, sin confirmación o con órdenes deshabilitadas. Las compras manuales activan las protecciones del backend (Stop Loss 3% y Take Profit 5%), informadas antes de confirmar. El vigía necesita que el backend siga abierto. Las operaciones del Radar conservan su propia ejecución por etapas y no agregan esas protecciones manuales.

La app no usa datos de demostración: rechaza el modo `mock`. Los datos ausentes aparecen como `—`. No se calculan cotizaciones, tasas, comisiones ni saldos ficticios. No hay reintentos automáticos de ejecución; ante un resultado incierto se debe consultar Actividad.

## Funciones pendientes

Este paquete no expone los endpoints propios de Aporte mensual, Plata quieta, perfil, transferencias ni evolución histórica. La lista de precios se limita al universo de mercado definido por el backend. Las pantallas se conservan sin datos y las acciones de planificación siguen deshabilitadas. No se utiliza el proxy al backend antiguo ni su MCP simulado.

Las funciones de noticias y jugadas siguen disponibles desde la terminal web del backend. El Radar está integrado en la app desde Invertir → Dólar MEP simple y desde el aviso del Inicio cuando el backend informa una oportunidad.

## Comprobaciones

```sh
# Motor: pruebas aisladas con broker en memoria, sin credenciales ni llamadas a IOL.
python3 -B -m unittest discover -s backend_hackaiol/tests -v

# Desde la raíz del proyecto: contrato Swift/HTTP, respuestas del motor y bloqueos.
bash iOSfrontApp/BrujulaTests/check_backend.sh
```

El script de contrato intercepta HTTP con `URLProtocol`; no contacta servicios externos ni ejecuta órdenes en IOL. Los datos de prueba no forman parte de los recursos de la app.

Contrato y terminal del backend: [backend_hackaiol/README.md](backend_hackaiol/README.md).
