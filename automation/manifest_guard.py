"""PayeeLock — automation/manifest_guard.py — Manifest validation + budget guard.
No private keys. Model cannot adjust limits at runtime. Original by Liena."""
from __future__ import annotations

import json
import math
import re
from typing import Any

CHAIN_ID = 44005
RPC = "https://rpc-test.qday.info"
TUSD8 = "0x456569838f1d43009A91ebA4263147Afd7233483"
CAP_GAS_TQDAY = 0.05
CAP_TRANSFER_TUSD8 = 2.5  # raised 1.0->2.5 per OWNER WRITTEN APPROVAL 2026-12-07 ("maximum aggregate transfer of 2.50 tUSD8 for the specific PayeeLock Aevum testnet demonstration"); now == CAP_SINGLE; guard logic unchanged; any transfer/aggregate >2.50 is still rejected.
CAP_SINGLE_TUSD8 = 2.5
CAP_TX = 12
ADDR_RE = re.compile(r"^0x[0-9a-fA-F]{40}$")


def validate_manifest(m: dict[str, Any]) -> list[str]:
    """Return list of violations (empty == valid)."""
    errs: list[str] = []
    # Required cap fields must be PRESENT (not silently defaulted). Absence slipped past once
    # CAP_TRANSFER rose to 2.5 (the .get fallback 2 <= 2.5), then BudgetLedger KeyError'd. (Lucy 2026-12-07)
    for _req in ("max_transactions", "max_total_gas_tqday", "max_total_transfer_tusd8", "max_single_transfer_tusd8"):
        if _req not in m:
            errs.append(f"missing required cap field: {_req}")
    # Reject non-finite numeric caps. NaN/inf bypass the `> CAP` comparisons below
    # (NaN > 2.5 is False), so a NaN cap would slip through as "within budget". (Lucy 2026-12-07)
    for _num in ("max_total_gas_tqday", "max_total_transfer_tusd8", "max_single_transfer_tusd8"):
        if _num in m:
            try:
                _f = float(m[_num])
            except (TypeError, ValueError):
                errs.append(f"non-numeric cap field: {_num}")
            else:
                if not math.isfinite(_f):
                    errs.append(f"non-finite cap field: {_num}")
    if m.get("chain_id") != CHAIN_ID:
        errs.append(f"chain_id must be {CHAIN_ID}")
    if m.get("rpc_url") != RPC:
        errs.append("rpc_url mismatch")
    if (m.get("token_contract") or "").lower() != TUSD8.lower():
        errs.append("token_contract must be official tUSD8")
    for value in (m.get("deployer_address"), *m.get("allowlisted_recipients", [])):
        if not ADDR_RE.match(str(value)):
            errs.append(f"invalid address: {value}")
    if m.get("max_transactions", 99) > CAP_TX:
        errs.append("max_transactions exceeds cap")
    if float(m.get("max_total_gas_tqday", 1)) > CAP_GAS_TQDAY:
        errs.append("gas cap exceeds 0.05 tQDAY")
    if float(m.get("max_total_transfer_tusd8", 2)) > CAP_TRANSFER_TUSD8:
        errs.append(f"transfer cap exceeds {CAP_TRANSFER_TUSD8} tUSD8")
    if float(m.get("max_single_transfer_tusd8", 3)) > CAP_SINGLE_TUSD8:
        errs.append("single transfer exceeds 2.50 tUSD8")
    for v in m.get("bytecode_hashes", {}).values():
        if not re.match(r"^0x[0-9a-f]{64}$", str(v)):
            errs.append("invalid bytecode hash")
    if not isinstance(m.get("approved"), bool):
        errs.append("missing approved flag")
    return errs


class BudgetLedger:
    """Enforces caps BEFORE each signature/broadcast, including worst-case remaining exposure."""

    def __init__(self, manifest: dict[str, Any]):
        self.max_tx = int(manifest["max_transactions"])
        self.max_gas = float(manifest["max_total_gas_tqday"])
        self.max_transfer = float(manifest["max_total_transfer_tusd8"])
        self.max_single = float(manifest["max_single_transfer_tusd8"])
        self.tx_count = 0
        self.gas_tqday = 0.0
        self.transfer_tusd8 = 0.0

    def check(self, tx_type: str, estimated_gas_tqday: float, transfer_tusd8: float = 0.0) -> str | None:
        """Return rejection reason or None if allowed."""
        if self.tx_count + 1 > self.max_tx:
            return "transaction count cap exceeded"
        if self.gas_tqday + estimated_gas_tqday > self.max_gas:
            return "gas cap exceeded (including estimate)"
        if transfer_tusd8 > self.max_single:
            return "single transfer cap exceeded"
        if self.transfer_tusd8 + transfer_tusd8 > self.max_transfer:
            return "aggregate transfer cap exceeded"
        return None

    def commit(self, estimated_gas_tqday: float, transfer_tusd8: float = 0.0) -> None:
        self.tx_count += 1
        self.gas_tqday += estimated_gas_tqday
        self.transfer_tusd8 += transfer_tusd8

    def snapshot(self) -> dict[str, Any]:
        return {"tx_count": self.tx_count, "gas_tqday": self.gas_tqday,
                "transfer_tusd8": self.transfer_tusd8, "caps": [self.max_tx, self.max_gas, self.max_transfer, self.max_single]}


def load_manifest(path: str) -> dict[str, Any]:
    with open(path, "r", encoding="utf-8") as f:
        m = json.load(f)
    errs = validate_manifest(m)
    if errs:
        raise ValueError("manifest invalid: " + "; ".join(errs))
    return m
