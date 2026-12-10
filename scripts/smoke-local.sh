#!/usr/bin/env bash
# PayeeLock — LOCAL-only end-to-end smoke on anvil (MockTUSDToken, chain 31337).
# Demonstrates: valid direct payment + agent payment (INV-C1..C5). LOCAL TESTS ONLY (prompt §16).
# Output: evidence/LOCAL_SMOKE_RUN_<ts>.txt (full run log) + evidence/LOCAL_SMOKE_<ts>.json (evidence).
set -euo pipefail
cd "$(dirname "$0")/../contracts"
ROOT="$(cd .. && pwd)"
TS=$(date -u +%Y%m%dT%H%MZ)
ANVIL_LOG="${TMPDIR:-/tmp}/payeelock_anvil_local_${TS}.log"
RUN_LOG="$ROOT/evidence/LOCAL_SMOKE_RUN_${TS}.txt"
JSON_FILE="$ROOT/evidence/LOCAL_SMOKE_${TS}.json"

# Stop only a previous harness Anvil on this port (never unrelated local chains on other ports).
PORT="${PAYEELOCK_ANVIL_PORT:-8545}"
pkill -f "anvil --port $PORT " 2>/dev/null || true
sleep 1
anvil --port "$PORT" --host 127.0.0.1 --block-time 1 >"$ANVIL_LOG" 2>&1 &
ANVIL_PID=$!
trap 'kill $ANVIL_PID 2>/dev/null || true' EXIT
sleep 3

forge script script/SmokeLocal.s.sol --broadcast --rpc-url "http://127.0.0.1:$PORT" > >(tee "$RUN_LOG") 2>&1
EXIT_CODE=$?

# Extract the evidence JSON between markers into evidence/LOCAL_SMOKE_<ts>.json.
set +e
sed -n '/SMOKE_EVIDENCE_JSON_BEGIN/,/SMOKE_EVIDENCE_JSON_END/p' "$RUN_LOG" | grep -oE '\{"chainId".*\}' | head -1 > "$JSON_FILE"
set -e

echo "smoke exit: $EXIT_CODE"
echo "evidence run: $RUN_LOG"
echo "evidence json: $JSON_FILE"
[ -s "$JSON_FILE" ] && { echo "evidence json content:"; head -c 400 "$JSON_FILE"; echo; }
exit $EXIT_CODE
