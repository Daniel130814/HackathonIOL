# IOL · App iOS

Frontend SwiftUI conectado a `backend_hackaiol`, la versión recibida como `backend_hackaiol-2`. Se conservan el diseño, las imágenes y la navegación. No hay datos de demostración, identidad ni montos precargados.

## Ejecutar

1. Desde la raíz del repositorio, ejecutá `bash iniciar_ios.command` y elegí **2** para consultar con la cuenta del equipo. Las credenciales se ingresan únicamente en el lanzador.
2. Abrí `Brujula.xcodeproj`, elegí el esquema **Brujula** y un simulador de iPhone en la misma Mac.
3. Presioná **⌘R**. Actualizá Inicio cuando el backend esté listo.

`HackaiolBackendService` usa `http://127.0.0.1:8766`, acepta únicamente loopback y rechaza datos del modo demo. No sigue redirecciones, almacena cookies ni maneja credenciales. En un iPhone físico se conserva el estado sin configurar, porque el servidor recibido solo acepta conexiones de la misma máquina.

## Funciones

- Saldo, patrimonio, cartera, protecciones, órdenes abiertas y resultados desde `/v1/sim/overview`.
- Orden manual por monto o cantidad: propuesta, revisión, confirmación explícita y ejecución.
- Mercado y variaciones del día en Invertir, con búsqueda y favoritos.
- Radar de dólar desde Dólar MEP simple: cotizaciones, escaneo y propuestas para comprar/vender dólares o armar un rulo.
- Cancelación de órdenes abiertas y cierre de operaciones con confirmación.
- Valores ausentes como `—`, sin fabricar historial, datos de perfil o cotizaciones.

El modo 2 es de consulta. El modo 3 requiere que la organización haya habilitado la cuenta en el simulador. La app respeta las órdenes deshabilitadas, las propuestas vencidas y los bloqueos del backend. No se envía ninguna orden al abrir la app o al tocar Revisar.

Las compras manuales ejecutadas activan las protecciones configuradas por el backend (Stop Loss 3% y Take Profit 5%), mostradas antes de confirmar. No hay reintentos automáticos de ejecución. Ante una respuesta incierta, consultá Actividad antes de enviar otra orden.

Aporte mensual y Plata quieta quedan sin datos y deshabilitados: sus endpoints dependen de otro backend y no se utiliza su proxy simulado. El perfil, las transferencias y el historial también quedan pendientes. El catálogo mostrado se limita al universo informado por el backend.

La app usa la API del backend, no el conector MCP del chat. El identificador `demo.brujula.ios.frontend` se conserva para actualizar la instalación anterior sin reemplazar la app original.

## Verificar

Desde la raíz del repositorio:

```sh
bash iOSfrontApp/BrujulaTests/check_backend.sh
```

Los tests interceptan las llamadas HTTP y usan el motor aislado; no requieren credenciales ni contactan IOL. Más información en [README del proyecto](../README.md).

## Diseño IOL × EVA

La interfaz adapta el sistema visual del TSX de referencia a SwiftUI: temas claro y oscuro, tipografía nativa con importes monoespaciados, encabezados violetas, acentos menta, tarjetas con esquinas marcadas y controles con estados explícitos. El botón de luna/sol cambia el tema y conserva la selección.

Se mantiene el backend y su confirmación de operaciones. Los datos de ejemplo, cotizaciones aleatorias, latencias y respuestas simuladas del prototipo React no se incorporan a la app.

El diseño se adapta a texto grande y usa texto e iconos además del color para indicar estados. Las capturas y las comprobaciones están en [docs/eva-ui.md](docs/eva-ui.md).

Para ejecutar las pruebas de interfaz, seleccioná el esquema **Brujula** en Xcode y presioná **⌘U**. Las pruebas usan un proveedor vacío, preferencias aisladas y no envían solicitudes al backend. El proyecto activa la condición `DEBUG` en la configuración de desarrollo; esos mecanismos de prueba se excluyen de Release.
