#!/bin/bash
# Brújula: inicia el backend en la Mac. Doble clic en Finder, o en Terminal: bash iniciar.command
# Las credenciales viven solo en este proceso: no se guardan en ningún archivo.
cd "$(dirname "$0")" || exit 1

if ! command -v python3 >/dev/null 2>&1; then
  echo "No encontré python3. Instalalo desde python.org (3.9 o más nuevo)."; exit 1
fi
if ! python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)'; then
  echo "Hace falta Python 3.9 o más nuevo."; exit 1
fi

# La app iOS habla con este backend en el puerto 8766. Lo que no es de acá (Aporte mensual,
# Plata quieta) va al backend viejo, si está corriendo con --port 8765.
export LEGACY_BACKEND_URL="${LEGACY_BACKEND_URL:-http://127.0.0.1:8765}"

echo ""
echo "Brújula: backend del simulador"
echo "  1) Demo: broker simulado, sin credenciales"
echo "  2) Simulador, solo mirar: no manda órdenes"
echo "  3) Simulador con órdenes: solo si la organización confirmó la cuenta"
read -r -p "Elegí 1, 2 o 3: " MODO

export IOL_ALLOW_ORDERS=0
case "$MODO" in
  2|3)
    export IOL_MODE=api
    read -r -p "Usuario de IOL: " IOL_USERNAME; export IOL_USERNAME
    read -r -s -p "Clave de IOL (no se muestra): " IOL_PASSWORD; echo; export IOL_PASSWORD
    if [ "$MODO" = "3" ]; then
      read -r -p "¿La organización confirmó que la cuenta está en el simulador? (si/no): " OK
      case "$(echo "$OK" | tr '[:upper:]' '[:lower:]')" in
        si|sí|s) export IOL_ALLOW_ORDERS=1 ;;
        *) echo "Arranco sin órdenes." ;;
      esac
    fi
    ;;
  *) export IOL_MODE=mock ;;
esac

exec python3 server.py --abrir
