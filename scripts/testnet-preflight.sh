#!/usr/bin/env bash
# PayeeLock — read-only Aevum preflight.
set -uo pipefail
cd "$(dirname "$0")/.."
exec python3 automation/runner.py --network aevum --mode preflight "$@"
