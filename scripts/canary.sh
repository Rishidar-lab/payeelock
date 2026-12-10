#!/usr/bin/env bash
# PayeeLock — Aevum Testnet read-only on-chain canary (§15, §16). REQUIRES approval to broadcast.
set -euo pipefail
cd "$(dirname "$0")/../contracts"
PAYEELOCK_CANARY_ROUTER="${PAYEELOCK_CANARY_ROUTER:?set PAYEELOCK_CANARY_ROUTER from deployments/aevum-testnet-manifest.json}"
PAYEELOCK_CANARY_REGISTRY="${PAYEELOCK_CANARY_REGISTRY:?set PAYEELOCK_CANARY_REGISTRY from deployments/aevum-testnet-manifest.json}"
forge script script/CanaryAevum.s.sol --broadcast --rpc-url aevum_testnet
