#!/usr/bin/env bash
# PayeeLock — canonical E2E entry point. No keys accepted. No testnet broadcast without approved manifest.
set -uo pipefail
cd "$(dirname "$0")/.."
exec python3 automation/runner.py "$@"
