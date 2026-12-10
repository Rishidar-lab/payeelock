#!/usr/bin/env bash
# PayeeLock — Aevum Testnet deployment (§16). REQUIRES human approval before running (§24).
# Usage: PAYEELOCK_DEPLOYER_PRIVATE_KEY=0x<key> ./scripts/deploy.sh
set -euo pipefail
cd "$(dirname "$0")/../contracts"
ROOT="$(cd .. && pwd)"
KEY="${PAYEELOCK_DEPLOYER_PRIVATE_KEY:?PAYEELOCK_DEPLOYER_PRIVATE_KEY must be set (approval required)}"
echo "=== PayeeLock Aevum Testnet deployment — deployment of PayeeRegistry + PaymentRouter (§16) ==="
echo "NOTE: user must confirm gas estimate and destination (§15, §24) before broadcasting."
forge script script/DeployAevumTestnet.s.sol --broadcast --rpc-url aevum_testnet 2>&1 | tee "$ROOT/evidence/AevumTestnet_Deployment_$(date -u +%Y%m%dT%H%MZ).txt"
echo "deploy.sh exit: $?"

# Persist manifest (vm.writeFile is often blocked by the sandbox; manual copy is the fallback):
MANIFEST="$ROOT/deployments/aevum-testnet-manifest.json"
mkdir -p "$ROOT/deployments"
if [ ! -s "$MANIFEST" ]; then
  echo "Deployment manifest is empty — extract the MANIFEST_JSON between the markers from the log:"
  echo "  sed -n '/MANIFEST_JSON_BEGIN/,/MANIFEST_JSON_END/p' evidence/AevumTestnet_Deployment_*.txt > deployments/aevum-testnet-manifest.json"
fi
echo "Also copy to web/public/aevum-testnet-manifest.json so the web app serves it:"
echo "  cp deployments/aevum-testnet-manifest.json web/public/aevum-testnet-manifest.json"
