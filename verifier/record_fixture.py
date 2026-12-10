#!/usr/bin/env python3
"""PayeeLock — verifier/record_fixture.py — record a REAL settlement receipt as an offline test fixture.

Runs the verifier against a live RPC (read-only; no key, no transaction) and stores every JSON-RPC
request/response it made, plus the invoice and manifest. `test_verify_payment.py` replays the file
offline, so the verifier is tested against real node output, not only against hand-built fakes.

Usage:
    python3 verifier/record_fixture.py --tx <hash> --invoice <invoice.json> --manifest <manifest.json> \\
        --rpc-url http://127.0.0.1:8545 --out verifier/fixtures/anvil_settlement_receipt.json
"""
from __future__ import annotations

import argparse
import json
import os
import sys
from datetime import datetime, timezone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from verify_payment import RpcClient, Verifier, load_invoice, load_manifest  # noqa: E402


class RecordingRpc(RpcClient):
    def __init__(self, url: str):
        super().__init__(url)
        self.calls: list[dict] = []

    def call(self, method: str, params: list, req_id=1) -> dict:
        out = super().call(method, params, req_id)
        self.calls.append({"method": method, "params": params, "result": out["result"]})
        return out


def main(argv=None) -> int:
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--tx", required=True)
    p.add_argument("--invoice", required=True)
    p.add_argument("--manifest", required=True)
    p.add_argument("--rpc-url", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--source", default="", help="free-text provenance note")
    a = p.parse_args(argv)
    invoice, manifest = load_invoice(a.invoice), load_manifest(a.manifest)
    rpc = RecordingRpc(a.rpc_url)
    result = Verifier(a.tx, invoice, rpc, manifest).verify()
    fixture = {
        "note": "REAL eth_* responses recorded from a node; replayed offline by test_verify_payment.py. "
                "Do not hand-edit the rpc_calls — re-record instead.",
        "source": a.source,
        "recorded_at_utc": datetime.now(timezone.utc).isoformat(),
        "status_when_recorded": result.status,
        "tx_hash": a.tx,
        "invoice": invoice,
        "manifest": manifest,
        "rpc_calls": rpc.calls,
    }
    with open(a.out, "w", encoding="utf-8") as f:
        json.dump(fixture, f, indent=1)
        f.write("\n")
    print(f"recorded {len(rpc.calls)} RPC calls -> {a.out} (verifier status: {result.status})")
    return 0 if result.status == "PASS" else 1


if __name__ == "__main__":
    sys.exit(main())
