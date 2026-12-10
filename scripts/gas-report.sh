#!/usr/bin/env bash
# PayeeLock — gas report for local tests (§14).
set -euo pipefail
cd "$(dirname "$0")/../contracts"
ROOT="$(cd .. && pwd)"
forge test --gas-report 2>&1 | tee "$ROOT/evidence/FOUNDRY_GAS_REPORT_$(date -u +%Y%m%dT%H%MZ).txt"
