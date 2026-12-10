#!/usr/bin/env bash
# PayeeLock — independent receipt verification (read-only, no wallet).
set -uo pipefail
cd "$(dirname "$0")/.."
exec python3 automation/runner.py --mode verify "$@"
