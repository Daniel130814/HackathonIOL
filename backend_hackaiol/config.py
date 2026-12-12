"""Configuración por variables de entorno. Ninguna credencial vive en archivos."""
import os
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent
DATA_DIR = BASE_DIR / "data"
STATIC_DIR = BASE_DIR / "static"

# mock: broker en memoria (demo y tests). api: API REST de IOL (durante el evento, el simulador).
MODE = os.getenv("IOL_MODE", "mock").strip().lower()
API_URL = os.getenv("IOL_API_URL", "https://api.iolinversiones.com").rstrip("/")
# Candado: en modo api no se manda ninguna orden si esto no vale 1.
ALLOW_ORDERS = os.getenv("IOL_ALLOW_ORDERS", "0") == "1"
# Segundo candado: solo opera si el libro tiene puntas con fecha de hoy (sábado: solo el simulador).
DATE_GUARD = os.getenv("IOL_DATE_GUARD", "1") == "1"

HOST = "127.0.0.1"
PORT = int(os.getenv("PORT", "8766"))
SETTLEMENT = os.getenv("IOL_SETTLEMENT", "T0").upper()      # T0 deja la plata de una venta disponible al instante
LEGACY_URL = os.getenv("LEGACY_BACKEND_URL", "").rstrip("/")  # backend viejo para Aporte mensual y Plata quieta

READS_PER_SECOND = float(os.getenv("IOL_READS_PER_SECOND", "4"))
ORDERS_PER_SECOND = 1.0
WATCH_INTERVAL_S = float(os.getenv("WATCH_INTERVAL_S", "2"))  # una cotización cada 2 s en segundo plano

FEE_PER_SIDE = float(os.getenv("IOL_FEE_PER_SIDE", "0.0075"))  # comisión + derechos + IVA por lado, hasta ver los de IOL
BUY_CAP = 1.015           # no pagar más de 1,5% sobre el último precio
SELL_FLOOR = 0.985        # no vender a menos de 1,5% bajo el último precio
LATE_SINCE_EVENT_PCT = 2.0
LATE_DAY_PCT = 4.0
MAX_EXPOSURE = 0.75
LADDER_MAX_SHARE = 0.10
PROPOSAL_TTL_S = 60
FOLLOW_SECONDS = 10
FOLLOW_EVERY_S = 2
LADDER_TTL_S = 15 * 60

BOND_PRICE_FACTOR = 100   # los bonos cotizan cada 100 VN, en pesos (AL30), en MEP (AL30D) y en cable (AL30C)
_BONDS = {"AL29", "AL30", "AL35", "AE38", "AL41", "GD29", "GD30", "GD35", "GD38", "GD41", "GD46"}
KNOWN_BONDS = _BONDS | {b + "D" for b in _BONDS} | {b + "C" for b in _BONDS}

# El simulador de la HackaIOL trata AL30, AL30D y AL30C como instrumentos distintos: comprar en una
# moneda y vender en otra da error 422 (probado el 12/12 a las 14:54). Sin eso no hay rulo ni compra o
# venta de dólares: quedan desactivados y el radar es solo información. IOL_CROSS_SPECIES=1 los habilita.
CROSS_SPECIES = os.getenv("IOL_CROSS_SPECIES", "0") == "1"

# Radar de arbitraje (dólar implícito)
ARB_TTL_S = 20             # el radar se vuelve a escanear si tiene más de 20 s
ARB_READ_GAP_S = 0.1       # pausa entre lecturas del radar, para dejar pasar al vigía de stops
ARB_SCAN_TIMEOUT_S = 45
ARB_SLIPPAGE = 0.0025      # la primera pata barre como mucho 0,25% desde la mejor punta
ARB_EXIT_SLIPPAGE = 0.01   # las patas siguientes aceptan hasta 1%: completar el rulo pesa más
ARB_MIN_NET_PCT = 0.10     # un rulo es rentable desde +0,10% neto de las cuatro comisiones
ARB_FOLLOW_S = 6
# "Plata en mano": antes de vender lo que se acaba de comprar (o de usar los dólares de una venta),
# el rulo espera a que IOL lo muestre disponible. Vender un segundo después lo rechaza (error 422).
ARB_SETTLE_WAIT_S = float(os.getenv("ARB_SETTLE_WAIT_S", "120"))
ARB_SETTLE_POLL_S = 3
