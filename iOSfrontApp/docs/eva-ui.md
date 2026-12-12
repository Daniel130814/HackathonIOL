# Interfaz IOL × EVA

Adaptación nativa del diseño recibido en TSX y de la referencia EVA-UI: https://www.ff.bio/ui/evangelion.

## Cambios

- Temas claro y oscuro persistentes, con la paleta violeta, navy y menta.
- Tarjetas con borde fino, esquinas marcadas y títulos separados del contenido.
- Resumen de patrimonio, efectivo por moneda y liquidación, cartera y mercado.
- Formularios de operación con campos visibles, pasos de revisión y confirmación explícita.
- Avisos de conexión y riesgo con texto, iconos y colores semánticos.
- Contraste reforzado en etiquetas pequeñas y navegación legible con texto grande.

La tipografía usa las fuentes nativas de iOS y cifras monoespaciadas. No se cargan fuentes ni componentes de React durante la ejecución de la app. No se agregó ningún dato del prototipo: las pantallas usan el backend o muestran el estado vacío.

## Capturas

Estas capturas pertenecen a las pruebas con proveedor vacío, sin datos de una cuenta.

[Modo claro](eva-light.png) · [Modo oscuro](eva-dark.png) · [Orden manual](eva-manual.png)

## Validación

| Comprobación | Resultado |
| --- | --- |
| Compilación Debug | Correcta |
| Compilación Release | Correcta |
| Tests del motor del backend | 36 aprobados |
| Contrato HTTP Swift/backend | Aprobado: JSON, monedas, nulos, IDs, expiración y bloqueos |
| Pruebas nativas de interfaz | 10 casos aprobados: navegación, temas, revisión minorista, privacidad y vencimiento |
| Tema persistente y hojas en oscuro | Aprobado |
| Texto grande y navegación | Aprobado |
| Formularios vacíos y funciones no disponibles | Mantienen las acciones deshabilitadas |
| Colores de texto y estados revisados | Relaciones de contraste mayores a 4,5:1 en las combinaciones comprobadas |

Las pruebas de interfaz comprueban antes de navegar que se haya activado el proveedor vacío. Las preferencias de prueba se guardan en un dominio separado. No se ejecutaron órdenes reales durante la validación.

## Repetir las pruebas

Desde la raíz de `HackathonIOL`:

```sh
(cd backend_hackaiol && python3 -B -m unittest discover -s tests -v)
bash iOSfrontApp/BrujulaTests/check_backend.sh
```

Para la interfaz: abrí `Brujula.xcodeproj`, seleccioná un simulador y ejecutá Product → Test (⌘U). Los resultados incluyen capturas de ambos temas y de los estados de las pantallas.

## Revisión para compradores minoristas

La revisión de una compra explica el importe, el costo de entrada orientativo, el débito total estimado y, cuando hay saldo actualizado, cuánto dinero quedaría y qué peso tendría la posición en la cuenta. Respeta la moneda recibida y no deduce importes multiplicando cantidades por cotizaciones, ya que algunos títulos cotizan por cada 100 unidades.

Los escenarios de caída del 3%, precio sin cambios y suba del 5% son ejemplos, no pronósticos. El costo de compra y venta de la propuesta se divide por mitades; se aplica cada mitad al importe de entrada y al de salida respectivamente. La suba para recuperar costos se calcula como `(1 + costo_por_lado) / (1 - costo_por_lado) - 1`. Con costos ausentes no se presenta un resultado neto ni un débito final estimado.

Se aclara que las ventas de protección se intentan preparar al concretarse la compra, que pueden fallar y que la vigilancia de caídas requiere mantener Brújula funcionando en la computadora. Las etiquetas de conexión y los mensajes de error evitan exponer detalles internos al usuario.

La información educativa sobre ejecución y protecciones se contrastó con [órdenes a precio límite de IOL](https://iol.invertironline.com/User/Articulo?articleId=4405703375131) y [condiciones de Stop Loss de IOL](https://iol.invertironline.com/User/Articulo?articleId=4405703353371).

La revisión permite actualizar precios cuando vence su vigencia. Una nueva revisión reinicia la casilla de confirmación y no envía órdenes por sí misma. Los ejemplos de interfaz de esta sección se generan solo dentro de las pruebas, con un proveedor vacío y sin conexión con una cuenta.

[Costos de la compra](retail-costs.png) · [Riesgos de la compra](retail-risks.png) · [Protecciones](retail-protections.png) · [Texto grande en oscuro](retail-large-dark.png)

La validación de esta revisión incluye los siete recorridos existentes y tres nuevos casos de compra. Los tres nuevos casos pasaron en una corrida aislada; se repitieron los dos visuales tras comprobar también el tamaño de letra dentro de la hoja. Los cálculos del contrato cubren comisiones en ambas operaciones, escenarios, moneda, saldo restante, peso en la cuenta y valores faltantes. Debug y Release compilan. No se enviaron órdenes reales.
