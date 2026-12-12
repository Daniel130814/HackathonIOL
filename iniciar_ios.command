#!/bin/bash
set -eu
IOL_PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"

# Python.org installations on macOS may have no default CA bundle.
# Use the existing system trust bundle only when no trust store was configured.
IOL_SYSTEM_CA="$(python3 -B - <<'PYCA'
import os
from pathlib import Path
import ssl
paths = ssl.get_default_verify_paths()
system_ca = Path('/etc/ssl/cert.pem')
if not os.environ.get('SSL_CERT_FILE') and not os.environ.get('SSL_CERT_DIR') and not paths.cafile and not paths.capath and system_ca.is_file():
    print(system_ca)
PYCA
)"
if [ -n "$IOL_SYSTEM_CA" ]; then
    export SSL_CERT_FILE="$IOL_SYSTEM_CA"
fi

# Check the local listener before the supplied launcher asks for credentials.
set +e
python3 -B - <<'PY'
import json
import socket
import sys
import urllib.request

with socket.socket() as listener:
    listener.settimeout(1)
    if listener.connect_ex(("127.0.0.1", 8766)) != 0:
        sys.exit(0)
try:
    with urllib.request.urlopen("http://127.0.0.1:8766/health", timeout=3) as response:
        health = json.load(response)
except Exception:
    health = {}
if health.get("mode") == "sim" and health.get("source") == "api_iol":
    print("El backend nuevo ya está iniciado. Podés abrir o actualizar la app iOS.")
    sys.exit(10)
if health.get("mode") in {"mcp_mock", "mcp_iol"}:
    print("El puerto 8766 está ocupado por el backend anterior de iOSiolAppDemo2.")
elif health.get("mode") == "mock":
    print("El backend está en modo demo; la app iOS necesita la cuenta del equipo.")
else:
    print("Hay otro servicio usando el puerto 8766.")
print("Cerrá ese servidor con Ctrl+C en su Terminal y volvé a ejecutar este lanzador.")
print("No se detuvo ningún proceso ni se solicitaron credenciales.")
sys.exit(1)
PY
IOL_PORT_STATUS=$?
set -e
case "$IOL_PORT_STATUS" in
    0) exec bash "$IOL_PROJECT_DIR/backend_hackaiol/iniciar.command" ;;
    10) exit 0 ;;
    *) exit "$IOL_PORT_STATUS" ;;
esac
