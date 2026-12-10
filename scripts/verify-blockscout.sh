#!/usr/bin/env bash
# PayeeLock — BlockScout source verification for deployed contracts on Aevum Testnet (§16).
# REQUIRES approval + verified source on blockscout (§24). Read-only (eth_getCode checks).
set -euo pipefail
cd "$(dirname "$0")/../contracts"
ROOT="$(cd .. && pwd)"
PAYEELOCK_ROUTER="${PAYEELOCK_ROUTER:?set PAYEELOCK_ROUTER from deployments/aevum-testnet-manifest.json}"
PAYEELOCK_REGISTRY="${PAYEELOCK_REGISTRY:?set PAYEELOCK_REGISTRY from deployments/aevum-testnet-manifest.json}"
BLOCKSCOUT_API_KEY="${BLOCKSCOUT_API_KEY:-}"  # optional: Blockscout instance verification needs no key; Forge 1.5.1 rejects --api-key-var (Lucy 2026-12-07)

echo "=== PayeeLock — BlockScout verification on Aevum Testnet (requires approval) ==="
echo "registry: $PAYEELOCK_REGISTRY"
echo "router:   $PAYEELOCK_ROUTER"

# Read-only checks first (eth_getCode non-empty via canary or a manual curl).
for ADDR in "$PAYEELOCK_REGISTRY" "$PAYEELOCK_ROUTER"; do
  echo "--- $ADDR code length:"
  curl -sS -m 20 -X POST https://rpc-test.qday.info -H 'Content-Type: application/json' \
    -d "{\"jsonrpc\":\"2.0\",\"method\":\"eth_getCode\",\"params\":[\"$ADDR\",\"latest\"],\"id\":1}" | \
    python3 -c 'import json,sys; r=json.load(sys.stdin); print("0x" + str(len(r.get("result","") or "") - 2) + " bytes")'
done

# Blockscout source verification (write/broadcast operation — approval required).
forge verify-contract --rpc-url aevum_testnet \
  --verifier blockscout \
  --verifier-url https://explorer-test.qday.info/api \
  "$PAYEELOCK_REGISTRY" "./src/PayeeRegistry.sol:PayeeRegistry" 2>&1 | tee "$ROOT/evidence/BLOCKSCOUT_VERIFY_REGISTRY_$(date -u +%Y%m%dT%H%MZ).txt"
forge verify-contract --rpc-url aevum_testnet \
  --verifier blockscout \
  --verifier-url https://explorer-test.qday.info/api \
  "$PAYEELOCK_ROUTER" "./src/PaymentRouter.sol:PaymentRouter" 2>&1 | tee "$ROOT/evidence/BLOCKSCOUT_VERIFY_ROUTER_$(date -u +%Y%m%dT%H%MZ).txt"
