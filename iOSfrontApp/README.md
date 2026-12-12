# IOL · Frontend iOS

Frontend SwiftUI copiado de `iOSiolAppDemo2` para visualizar y recorrer la app sin backend, APIs, MCP ni credenciales.

## Abrir la app

1. Abrí `Brujula.xcodeproj` en Xcode.
2. Seleccioná el esquema **Brujula** y un simulador de iPhone.
3. Presioná **Run** (`⌘R`).

Requiere Xcode con un SDK de iOS 17 o posterior. Para visualizarla en el simulador no hace falta configurar una cuenta de desarrollador.

Se conservan el diseño, las imágenes, la navegación, las categorías y los controles del proyecto original. Las pantallas arrancan vacías: sin perfil, saldos, tenencias, movimientos, cotizaciones, tasas, packs ni favoritos precargados. Los formularios no incluyen montos ni activos preseleccionados. Los valores no disponibles se muestran como `—`.

## Integración posterior

`Brujula/Services/IOLBackendServiceProtocol.swift` define el contrato utilizado por las vistas. `UnconfiguredBackendService`, seleccionado en `BrujulaApp.swift`, mantiene el estado sin configurar: devuelve listas vacías y no fabrica datos ni resultados. Los cálculos y las operaciones permanecen deshabilitados.

La integración con el MCP y la API oficiales queda pendiente. Al recibir el backend se podrá implementar el contrato y reemplazar el proveedor en `BrujulaApp.swift`. El frontend no realiza solicitudes de red ni almacena credenciales.

No se copió la carpeta `Backend`, el cliente HTTP ni archivos de credenciales. El identificador de la app es `demo.brujula.ios.frontend` para poder instalarla junto a la app original.

## Verificar el estado vacío

```sh
swiftc -parse-as-library Brujula/Models/Allocation.swift Brujula/Models/IOLModels.swift Brujula/Services/IOLBackendServiceProtocol.swift Brujula/Services/UnconfiguredBackendService.swift BrujulaTests/FrontendChecks.swift -o /tmp/iol-frontend-checks
/tmp/iol-frontend-checks
```
