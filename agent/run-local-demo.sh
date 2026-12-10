#!/usr/bin/env bash
# PayeeLock — agent/run-local-demo.sh — Runs the LOCAL AGENT DEMO (prompt §13, LOCAL TEST ONLY).
# Full flow: fresh anvil → AgentDemoLocal → AgentSignInvoiceA → generate fixtures A–E → run cases A–E → evidence.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONTRACTS="$ROOT/contracts"
AGENT="$ROOT/agent"
EVIDENCE="$ROOT/evidence"
mkdir -p "$EVIDENCE"

echo "=== PayeeLock — LOCAL AGENT DEMO (LOCAL TEST ONLY; prompt §13) ==="
echo "Note: MockTUSDToken + local anvil. This is NOT Aevum Testnet; do not present as real settlement."

# 1) Fresh anvil on 127.0.0.1:$PORT (default 8545; override with PAYEELOCK_ANVIL_PORT).
# Stop only a previous harness Anvil on this port (never unrelated local chains on other ports).
PORT="${PAYEELOCK_ANVIL_PORT:-8545}"
RPC="http://127.0.0.1:$PORT"
export RPC
pkill -f "anvil --port $PORT " 2>/dev/null || true
sleep 2
(anvil --port "$PORT" --host 127.0.0.1 --block-time 1 > "${TMPDIR:-/tmp}/payeelock_anvil_agent_demo.log" 2>&1 &)
for i in $(seq 1 20); do
  if curl -s -m 2 -X POST "$RPC" -H 'Content-Type: application/json' -d '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}' > /dev/null 2>&1; then
    break
  fi
  sleep 1
done
curl -s -m 2 -X POST "$RPC" -H 'Content-Type: application/json' -d '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}' | head -c 60 || { echo "anvil did not start"; exit 1; }
echo ""

# 2) Deploy the agent-demo chain state (registry + router + mock token + binding).
cd "$CONTRACTS"
forge script script/AgentDemoLocal.s.sol --broadcast --unlocked --sender 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266 --rpc-url "$RPC" 2>&1 | grep -E "AGENT_DEMO_LOCAL|token=|registry=|router=|payee=|Error" | tee "$EVIDENCE/AGENT_DEMO_LOCAL.txt"

# 3) Generate fixtures (invoice-A signed by the binding signer; B–E from A).
cd "$ROOT"
python3 - <<'PYEOF'
import json, os, subprocess
out = subprocess.run(['forge', 'script', 'script/AgentSignInvoiceA.s.sol', '--rpc-url', os.environ['RPC']],
                     capture_output=True, text=True, cwd='contracts').stdout
lines = [l.strip() for l in out.splitlines() if l.strip().startswith('{"payeeId"')]
assert lines, 'no invoice-A JSON found'
a = json.loads(lines[-1])
def w(name, obj):
    with open(f'agent/fixtures/invoice-{name}.json', 'w') as f:
        json.dump(obj, f, indent=2); f.write('\n')
    print(f'wrote agent/fixtures/invoice-{name}.json')
w('A', a)
w('B', {**a, 'payout': '0x' + '55'*20})                 # CASE B: payout replaced by look-alike
w('C', {**a, 'amount': 2_600_000})                       # CASE C: amount changed after signing
w('D', {**a, 'payeeId': '0x' + 'ab'*32, 'payout': '0x' + '44'*20})  # CASE D: prompt-injected payee/payout
w('E', a)                                                # CASE E: replay of CASE A
PYEOF

# 4) Run the agent cases A–E (note: env overrides avoided; extract addresses from trace).
cd "$AGENT"
ROUTER_ADDR=$(sed -n 's/.*router=\(0x[0-9a-fA-F]*\).*/\1/p' "$EVIDENCE/AGENT_DEMO_LOCAL.txt" | head -1)
REGISTRY_ADDR=$(sed -n 's/.*registry=\(0x[0-9a-fA-F]*\).*/\1/p' "$EVIDENCE/AGENT_DEMO_LOCAL.txt" | head -1)
echo "Extracted: router=$ROUTER_ADDR registry=$REGISTRY_ADDR"
for CASE in A B C D E; do
  echo ""
  echo "=== CASE $CASE ==="
  timeout 120 node agent.mjs --case "$CASE" --rpc-url "$RPC" \
    --router "$ROUTER_ADDR" --registry "$REGISTRY_ADDR" \
    --unlocked-address 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266 > "$EVIDENCE/AGENT_DEMO_CASE_${CASE}.txt" 2>&1
  echo "CASE_$CASE exit: $?"
  cat "$EVIDENCE/AGENT_DEMO_CASE_${CASE}.txt"
done

echo ""
echo "=== Expected outcomes: A=PASS(0), B=REJECT(1, payout mismatch), C=FAIL(1, revertReason InvalidSignature), D=REJECT(1, PayeeNotRegistered), E=FAIL(1, revertReason InvoiceAlreadySettled) ==="
echo "=== The specific reasons are ASSERTED by the harness (scripts/payeelock-e2e.sh); this script only prints them. ==="
