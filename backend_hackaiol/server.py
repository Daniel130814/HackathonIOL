"""Servidor local de Brújula: API para la app iOS y terminal web en http://127.0.0.1:8766.

Correr:  python server.py [--abrir]   (modo mock por defecto; ver README para el modo api)
"""
import json
import os
import re
import sys
import threading
import urllib.error
import urllib.parse
import urllib.request
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import config
from engine import Engine, EngineError
from iol_api import IOLApi, IOLApiError
from mock_broker import MockBroker

ALLOWED_HOSTS = {f"127.0.0.1:{config.PORT}", f"localhost:{config.PORT}"}
ALLOWED_ORIGINS = {f"http://127.0.0.1:{config.PORT}", f"http://localhost:{config.PORT}"}
# Un front propio en otro puerto de esta misma máquina (localhost:3000, 5173...) también puede llamar.
# El origen "null" (archivo abierto suelto, iframe aislado) no: cualquier página podría disfrazarse así.
LOCAL_ORIGIN = re.compile(r"^http://(localhost|127\.0\.0\.1)(:\d{1,5})?$")
STATIC_TYPES = {".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8",
                ".css": "text/css; charset=utf-8", ".json": "application/json; charset=utf-8",
                ".svg": "image/svg+xml", ".png": "image/png", ".ico": "image/x-icon"}


def build_engine():
    if config.MODE == "api":
        broker = IOLApi(config.API_URL, os.getenv("IOL_USERNAME", ""), os.getenv("IOL_PASSWORD", ""))
        return Engine(broker, allow_orders=config.ALLOW_ORDERS)
    if config.MODE != "mock":
        raise IOLApiError("IOL_MODE tiene que ser mock o api.")
    return Engine(MockBroker(), allow_orders=True)


def make_handler(engine):
    get_routes = {"/health": engine.health, "/v1/sim/overview": engine.overview,
                  "/v1/playbook": engine.playbook_public, "/v1/trace": engine.trace,
                  "/v1/arb/radar": engine.radar, "/v1/sim/movers": engine.movers,
                  "/v1/idle/options": engine.idle_options}
    post_routes = {"/v1/sim/cancel": engine.cancel, "/v1/sim/protection/delete": engine.delete_protection,
                   "/v1/event/new": engine.new_event, "/v1/event/propose": engine.propose,
                   "/v1/event/execute": engine.execute, "/v1/event/close": engine.close_run,
                   "/v1/dev/shock": engine.shock,
                   "/v1/arb/scan": lambda body: engine.radar(force=True), "/v1/arb/propose": engine.propose_fx,
                   "/v1/sim/movers/scan": lambda body: engine.movers(force=True),
                   "/v1/idle/refresh": lambda body: engine.idle_options(force=True),
                   "/v1/idle/propose": engine.idle_propose, "/v1/idle/execute": engine.idle_execute}

    class Handler(BaseHTTPRequestHandler):
        server_version = "Brujula/1"

        def log_message(self, fmt, *args):
            pass   # sin log de requests: podrían llevar datos de la cuenta

        def _send(self, status, payload, content_type="application/json; charset=utf-8"):
            body = payload if isinstance(payload, bytes) else json.dumps(payload, ensure_ascii=False).encode()
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self._cors_headers()
            self.end_headers()
            self.wfile.write(body)

        def _cors_headers(self):
            if getattr(self, "_cors", None):
                self.send_header("Access-Control-Allow-Origin", self._cors)
                self.send_header("Vary", "Origin")

        def _guard(self):
            # Solo local: Host exacto y, si hay Origin, una página de esta misma máquina.
            self._cors = None
            if self.headers.get("Host") not in ALLOWED_HOSTS:
                self._send(403, {"error": "Host no permitido."})
                return False
            origin = self.headers.get("Origin")
            if origin and not LOCAL_ORIGIN.match(origin):
                self._send(403, {"error": "Origen no permitido: el front tiene que correr en esta máquina (localhost)."})
                return False
            if origin and origin not in ALLOWED_ORIGINS:
                self._cors = origin
            return True

        def do_OPTIONS(self):
            if not self._guard():
                return
            self.send_response(204)
            self._cors_headers()
            self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
            self.send_header("Access-Control-Allow-Headers", "Content-Type")
            self.send_header("Access-Control-Max-Age", "600")
            self.send_header("Content-Length", "0")
            self.end_headers()

        def _static(self, path):
            """Un front propio puesto en static/ se abre en http://127.0.0.1:8766/static/archivo.html."""
            root = config.STATIC_DIR.resolve()
            target = (root / urllib.parse.unquote(path[len("/static/"):])).resolve()
            if root not in target.parents or not target.is_file() or target.suffix not in STATIC_TYPES:
                return self._send(404, {"error": "Archivo inexistente."})
            return self._send(200, target.read_bytes(), STATIC_TYPES[target.suffix])

        def _body(self):
            length = int(self.headers.get("Content-Length") or 0)
            if length > 65536:
                raise EngineError("Cuerpo demasiado grande.", 413)
            try:
                data = json.loads(self.rfile.read(length) or b"{}") if length else {}
            except ValueError:
                raise EngineError("JSON inválido.") from None
            if not isinstance(data, dict):
                raise EngineError("Se esperaba un objeto JSON.")
            return data

        def _run(self, handler, *args):
            try:
                self._send(200, handler(*args))
            except EngineError as exc:
                self._send(exc.status, {"error": str(exc)})
            except IOLApiError as exc:
                self._send(502, {"error": str(exc)})
            except (ValueError, TypeError) as exc:
                self._send(400, {"error": f"Dato inválido: {exc}"})
            except Exception as exc:   # nunca se devuelve un traceback
                self._send(500, {"error": f"Error interno ({type(exc).__name__})."})

        def _proxy(self, method):
            """Lo que no es de este backend (Aporte mensual, Plata quieta) va al backend viejo."""
            if not config.LEGACY_URL or not self.path.startswith("/v1/"):
                return False
            length = int(self.headers.get("Content-Length") or 0)
            data = self.rfile.read(length) if length else None
            request = urllib.request.Request(config.LEGACY_URL + self.path, data=data, method=method)
            request.add_header("Content-Type", "application/json")
            try:
                with urllib.request.urlopen(request, timeout=15) as response:
                    self._send(response.status, response.read())
            except urllib.error.HTTPError as exc:
                self._send(exc.code, exc.read())
            except (urllib.error.URLError, OSError):
                self._send(502, {"error": "El backend de Aporte mensual no responde."})
            return True

        def do_GET(self):
            if not self._guard():
                return
            path = self.path.split("?")[0]
            if path == "/" and (config.STATIC_DIR / "app" / "index.html").exists():
                # La raíz abre el front React de Brújula; la terminal original sigue en /terminal.
                self.send_response(302)
                self.send_header("Location", "/static/app/index.html")
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            if path in ("/", "/terminal"):
                return self._send(200, (config.STATIC_DIR / "terminal.html").read_bytes(), "text/html; charset=utf-8")
            if path.startswith("/static/"):
                return self._static(path)
            if path in get_routes:
                return self._run(get_routes[path])
            if not self._proxy("GET"):
                self._send(404, {"error": "Ruta inexistente."})

        def do_POST(self):
            if not self._guard():
                return
            path = self.path.split("?")[0]
            if path in post_routes:
                try:
                    body = self._body()
                except EngineError as exc:
                    return self._send(exc.status, {"error": str(exc)})
                return self._run(post_routes[path], body)
            if not self._proxy("POST"):
                self._send(404, {"error": "Ruta inexistente."})

    return Handler


def main():
    try:
        engine = build_engine()
    except IOLApiError as exc:
        print(f"No se pudo iniciar: {exc}")
        sys.exit(1)
    if engine.broker.mode == "api":
        try:
            engine.broker.health()   # sin login: separa un problema de red de uno de la cuenta
            print("1/2 La API de IOL responde.")
        except IOLApiError as exc:
            print(f"1/2 La API de IOL no responde bien: {exc}")
            print("    Esto pasa antes del login: es la red o un bloqueo, no la clave.")
            print("    Probá abrir https://api.iolinversiones.com/health en el navegador y avisá en #soporte-mcp-iol.")
            sys.exit(1)
        try:
            _, _, equity, _ = engine.account()   # falla rápido si las credenciales no andan
            print(f"2/2 Login y cuenta OK. Patrimonio inicial: ARS {equity:,.2f}")
        except IOLApiError as exc:
            print(f"2/2 No se pudo entrar a la cuenta: {exc}")
            if "403" in str(exc):
                print("    403 = la API responde pero no deja entrar con esta cuenta. Revisá:")
                print("    - Que la organización ya haya habilitado esta cuenta en el simulador (número de comitente).")
                print("    - Que el usuario sea el mismo con el que entrás a la web de IOL.")
                print("    - Si sigue igual, pasá el texto del error (sin usuario ni clave) en #soporte-mcp-iol.")
            elif "401" in str(exc) or "credenciales" in str(exc):
                print("    Usuario o clave incorrectos. Volvé a abrir el lanzador y escribilos de nuevo.")
            sys.exit(1)
    engine.prime()
    engine.start_watcher()
    server = ThreadingHTTPServer((config.HOST, config.PORT), make_handler(engine))
    url = f"http://127.0.0.1:{config.PORT}"
    print(f"Brújula en {url}  |  modo: {config.MODE}  |  "
          f"órdenes: {'HABILITADAS' if engine.allow_orders else 'desactivadas'}  |  plazo: {config.SETTLEMENT}")
    print("Dejá esta ventana abierta: el vigía de stops corre acá. Ctrl+C para cortar.")
    if "--abrir" in sys.argv:
        threading.Timer(1.0, webbrowser.open, args=(url,)).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        engine.stop_watcher()
        server.server_close()


if __name__ == "__main__":
    main()
