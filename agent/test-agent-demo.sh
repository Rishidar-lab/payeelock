#!/usr/bin/env bash
# PayeeLock — agent/test-agent-demo.sh — Approval-gated Aevum Testnet agent demo runner (prompt §13, §24).
# Runs Cases A–E against the deployed Aevum Testnet contracts. REQUIRES human approval (§24).
set -euo pipefail
cd "$(dirname "$0")"

ROUTER="${PAYEELOCK_AGENT_TESTNET_ROUTER:?set PAYEELOCK_AGENT_TESTNET_ROUTER from deployments/aevum-testnet-manifest.json}"
REGISTRY="${PAYEELOCK_AGENT_TESTNET_REGISTRY:?set PAYEELOCK_AGENT_TESTNET_REGISTRY from deployments/aevum-testnet-manifest.json}"
PAYER_KEY="${AGENT_DEMO_PAYER_PRIVATE_KEY:?approval-gated: set a disposable test wallet private key (NEVER committed)}"

echo "=== PayeeLock — TESTNET AGENT DEMO (Aevum Testnet, approval-gated) ==="
echo "WARNING: Real settlement on Aevum Testnet requires approval (§24). Fixtures are local-chain fixtures; regenerate for the real tUSD8 before running."
for CASE in A B C D E; do
  echo ""
  echo "=== CASE $CASE ==="
  timeout 180 node agent.mjs --case "$CASE" --rpc-url aevum_testnet \
    --router "$ROUTER" --registry "$REGISTRY" --private-key "$PAYER_KEY" || true
  echo "CASE_$CASE exit: $?"
done
