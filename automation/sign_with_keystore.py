#!/usr/bin/env python3
"""PayeeLock — OWNER-LAUNCHED restricted keystore signer (manual unlock gate).

Run only in the owner's own terminal. Validates an approved manifest + tx request,
prompts for the keystore password with getpass (no echo), signs a STRUCTURED tx,
and prints ONLY the tx hash. Never broadcasts. Never exposes keys or passwords.

Usage (owner, in own terminal):
    python3 automation/sign_with_keystore.py --manifest <approved-manifest> --request <request.json>

The coding agent does NOT run this helper; it cannot see the password.
"""
from __future__ import annotations

import argparse
import getpass
import json
import os
import stat
import sys
from pathlib import Path

from eth_account import Account

ALLOWED_TX_TYPES = {
    "deploy_registry", "deploy_router", "authorize_attester", "register_payee",
    "approve_bounded", "pay_invoice", "grant_agent", "revoke_agent", "schedule_rotation",
}
ZERO_GAS_CAP = 0.05  # tQDAY — unapproved default from policy


def main() -> int:
    os.umask(0o077)
    if not sys.stdin.isatty():
        print("BLOCKED: owner terminal (TTY) required at the unlock gate.")
        return 2
    p = argparse.ArgumentParser()
    p.add_argument("--manifest", required=True)
    p.add_argument("--request", required=True)
    p.add_argument("--keystore", default="")
    a = p.parse_args()

    manifest = json.loads(Path(a.manifest).read_text())
    request = json.loads(Path(a.request).read_text())
    if not manifest.get("approved"):
        print("BLOCKED: manifest not approved by owner")
        return 2
    if manifest.get("chain_id") != 44005:
        print("BLOCKED: wrong chain (44005 only)")
        return 2
    if request.get("chain_id") != 44005:
        print("BLOCKED: request targets wrong chain")
        return 2
    tx_type = request.get("tx_type", "")
    if tx_type not in ALLOWED_TX_TYPES or tx_type not in manifest.get("expected_transaction_types", []):
        print("BLOCKED: tx type not allowlisted/approved")
        return 2
    if request.get("to") not in manifest.get("allowlisted_recipients", []):
        print("BLOCKED: recipient not allowlisted")
        return 2
    if float(request.get("estimated_gas_tqday", 1)) > ZERO_GAS_CAP:
        print("BLOCKED: gas exposure cap exceeded")
        return 2
    if float(request.get("transfer_tusd8", 0)) > float(manifest.get("max_single_transfer_tusd8", 0)):
        print("BLOCKED: single transfer cap exceeded")
        return 2

    ks = Path(a.keystore or (Path.home() / ".local/share/payeelock-test-wallet"))
    files = list(ks.glob("UTC--*.json"))
    if not files:
        print("BLOCKED: no encrypted keystore found")
        return 2
    password = getpass.getpass("Keystore password (not echoed, not stored): ")
    key = Account.decrypt(json.loads(files[0].read_text()), password)
    acct = Account.from_key(key)
    # Structured tx only — no raw arbitrary tx accepted.
    tx = {
        "chainId": 44005,
        "nonce": int(request["nonce"]),
        "to": request["to"],
        "data": request["data"],
        "gas": int(request["gas"]),
        "maxFeePerGas": int(request["maxFeePerGas"]),
        "maxPriorityFeePerGas": int(request["maxPriorityFeePerGas"]),
        "value": 0,
    }
    signed = acct.sign_transaction(tx)
    out = ks / f"signed-{signed.tx_hash.hex()[:16]}.json"
    out.write_text(json.dumps({"raw_transaction": signed.raw_transaction.hex(), "tx_hash": signed.tx_hash.hex()}))
    os.chmod(out, stat.S_IRUSR | stat.S_IWUSR)
    del password, key, acct
    print("SIGNED: YES (not broadcast)")
    print(f"TX_HASH: 0x{signed.tx_hash.hex()}")
    print(f"SIGNED_TX_FILE: {out} (0600 — broadcast manually only after approval)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
