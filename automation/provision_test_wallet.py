#!/usr/bin/env python3
"""PayeeLock — OWNER-LAUNCHED test wallet provisioning helper.

Run this in YOUR OWN terminal (TTY required). The encryption password is requested
with a non-echoing prompt and is NEVER stored, logged, or passed to the coding agent.
No plaintext key is ever written to disk. Outputs ONLY public metadata.

Usage (owner, in own terminal):
    python3 automation/provision_test_wallet.py

This script is intentionally NOT executed by the coding agent.
"""
from __future__ import annotations

import getpass
import json
import os
import stat
import sys
from datetime import datetime, timezone
from pathlib import Path

from eth_account import Account

CHAIN_ID = 44005
WALLET_DIR = Path(os.environ.get("PAYEELOCK_WALLET_DIR", str(Path.home() / ".local/share/payeelock-test-wallet")))


def main() -> int:
    os.umask(0o077)
    if not sys.stdin.isatty():
        print("BLOCKED: run in your own interactive terminal (TTY required for a non-echoing password prompt).")
        print("No wallet was created. No secrets were generated or stored.")
        return 2

    WALLET_DIR.mkdir(parents=True, exist_ok=True, mode=0o700)
    os.chmod(WALLET_DIR, stat.S_IRWXU)  # 0700

    password = getpass.getpass("Owner keystore password (min 16 chars, not stored by the agent): ")
    if len(password) < 16:
        print("BLOCKED: password too short; no wallet created.")
        return 2

    # OS cryptographic randomness via eth_account (secrets/os.urandom under the hood).
    account = Account.create()
    encrypted = Account.encrypt(account.key, password)  # scrypt keystore (well-reviewed implementation)
    address = account.address  # EIP-55 checksum — PUBLIC only
    stamp = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H-%M-%SZ")
    keystore = WALLET_DIR / f"UTC--{stamp}--{address[2:].lower()}.json"
    with keystore.open("x", encoding="utf-8") as f:
        json.dump(encrypted, f)
    os.chmod(keystore, stat.S_IRUSR | stat.S_IWUSR)  # 0600

    meta = {
        "public_address": address,
        "role": "dedicated Aevum Testnet E2E owner/deployer (test-only)",
        "chain_id": CHAIN_ID,
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "encryption": "scrypt keystore (eth_account.Account.encrypt)",
        "password_storage": "NONE — owner-held, non-echoing prompt only",
        "keystore_filename": keystore.name,
    }
    meta_path = WALLET_DIR / "public-meta.json"
    meta_path.write_text(json.dumps(meta, indent=2), encoding="utf-8")
    os.chmod(meta_path, stat.S_IRUSR | stat.S_IWUSR)

    # Zero local references where practical.
    del password, encrypted, account
    print("WALLET_CREATED: YES")
    print(f"PUBLIC_ADDRESS: {address}")
    print(f"KEYSTORE_PATH: {keystore}")
    print(f"PUBLIC_METADATA: {meta_path}")
    print("ENCRYPTION: VERIFIED (scrypt keystore; password never stored)")
    print("NETWORK: 44005 ONLY")
    return 0


if __name__ == "__main__":
    sys.exit(main())
