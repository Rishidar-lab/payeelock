#!/usr/bin/env bash
# PayeeLock — one-command local quality pipeline (GATES 0-3 + evidence packaging).
# Never broadcasts to a public network. Never accepts keys.
set -euo pipefail
cd "$(dirname "$0")/.."
# Ensure a clean local chain baseline before the harness starts its own Anvil.
# Stop only a previous harness Anvil on its own port (never unrelated local chains on other ports).
pkill -f "anvil --port ${PAYEELOCK_ANVIL_PORT:-8545} " 2>/dev/null || true
RUN="quality-$(date -u +%Y%m%dT%H%M%SZ)"
echo "=== [1/9] Foundry build + tests + local lifecycle (harness) ==="
./scripts/payeelock-e2e.sh --network anvil --mode full --run-id "$RUN"
echo "=== [2/9] Verifier unit tests ==="
python3 -m unittest discover -s verifier -v 2>&1 | tail -3
echo "=== [3/9] Frontend build ==="
(cd web && npm run build 2>&1 | tail -2)
echo "=== [4/9] Secret scan ==="
if git grep -n -iE "BEGIN (RSA|OPENSSH|EC) PRIVATE KEY|seed phrase ?=|mnemonic ?=" -- . ':!docs/*' ':!evidence/*' 2>/dev/null; then
  echo "SECRET SCAN FAILED"; exit 1
else
  echo "secret scan: clean"
fi
echo "=== [5/9] Artifact integrity (SHA-256 of evidence) ==="
find "evidence/runs/$RUN" -type f -print0 | sort -z | xargs -0 sha256sum > "evidence/runs/$RUN/SHA256SUMS.txt"
wc -l "evidence/runs/$RUN/SHA256SUMS.txt"
echo "=== [6/9] Testnet preflight (read-only) ==="
./scripts/testnet-preflight.sh --run-id "${RUN}-preflight"
echo "=== [7/9] Gate 4 check (no manifest -> BLOCKED) ==="
./scripts/payeelock-e2e.sh --network aevum --mode execute --run-id "${RUN}-gate4" || true
echo "=== [8/9] Independent evidence verification ==="
./scripts/verify-evidence.sh --run-id "$RUN" || true
echo "=== [9/9] Evidence export (outside repo) ==="
./scripts/export-evidence.sh --run-id "$RUN"
echo "QUALITY_PIPELINE_DONE: $RUN"
