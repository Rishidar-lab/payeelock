#!/usr/bin/env bash
# PayeeLock — sanitized evidence export outside the repository.
set -uo pipefail
cd "$(dirname "$0")/.."
exec python3 automation/runner.py --mode export "$@"
