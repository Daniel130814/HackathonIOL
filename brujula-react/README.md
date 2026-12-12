# Brújula · front React (IOL × EVA-UI)

Front en React + Vite + Tailwind conectado al backend de Brújula (`backend_hackaiol`).

## Usarlo (sin instalar nada)
El build ya está copiado en `backend_hackaiol/static/app/`.
1. `iniciar.bat` (Windows) o `bash iniciar.command` (Mac) y elegí el modo.
2. Abrí `http://127.0.0.1:8766/static/app/index.html`.

## Desarrollar (necesita Node 18+)
```
npm install
npm run dev        # http://localhost:5173, llama al backend en 127.0.0.1:8766
npm run build      # genera dist/
```
Después del build, copiá el contenido de `dist/` a `backend_hackaiol/static/app/`.

## Rutas del backend que usa
- `GET /health`, `GET /v1/sim/overview`, `GET /v1/trace`
- `POST /v1/event/propose` → `POST /v1/event/execute` (con confirmación del usuario)
- `POST /v1/sim/cancel`
