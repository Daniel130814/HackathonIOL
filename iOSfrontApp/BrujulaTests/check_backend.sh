#!/bin/bash
set -euo pipefail
IOL_PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IOL_CHECK_BACKEND="${1:-$IOL_PROJECT_ROOT/../backend_hackaiol}"
IOL_CHECK_TMP="$(mktemp -d "${TMPDIR:-/tmp}/iol-contract.XXXXXX")"
trap 'rm -rf "$IOL_CHECK_TMP"' EXIT

python3 -B - "$IOL_CHECK_BACKEND" "$IOL_CHECK_TMP/fixtures.json" <<'PY'
import json
import sys
import tempfile
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from engine import Engine
from mock_broker import MockBroker
with tempfile.TemporaryDirectory() as temporary:
    engine = Engine(MockBroker(), data_dir=temporary)
    engine.prime()
    fixtures = {
        "health": engine.health(),
        "overview": engine.overview(),
        "movers": engine.movers(force=True),
        "radar": engine.radar(force=True),
        "proposal": engine.propose({"play_id": "manual", "symbol": "GGAL", "side": "buy", "amount": 100000}),
        "fx_proposal": engine.propose_fx({"mode": "buy_usd", "amount_ars": 100000}),
    }
    Path(sys.argv[2]).write_text(json.dumps(fixtures))
PY

swiftc -swift-version 5 -module-cache-path "$IOL_CHECK_TMP/modules" -parse-as-library \
  "$IOL_PROJECT_ROOT/Brujula/Models/Allocation.swift" \
  "$IOL_PROJECT_ROOT/Brujula/Models/IOLModels.swift" \
  "$IOL_PROJECT_ROOT/Brujula/Models/SimulatorModels.swift" \
  "$IOL_PROJECT_ROOT/Brujula/Models/MarketModels.swift" \
  "$IOL_PROJECT_ROOT/Brujula/Services/IOLBackendServiceProtocol.swift" \
  "$IOL_PROJECT_ROOT/Brujula/Services/HackaiolBackendService.swift" \
  "$IOL_PROJECT_ROOT/BrujulaTests/BackendContractChecks.swift" \
  -o "$IOL_CHECK_TMP/checks"
"$IOL_CHECK_TMP/checks" "$IOL_CHECK_TMP/fixtures.json"
