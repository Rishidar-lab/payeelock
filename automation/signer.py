"""PayeeLock — automation/signer.py — Isolated signer boundary.
The orchestrator NEVER sees or holds a private key. Human-controlled external command only.
No arbitrary destinations; no arbitrary calldata; no key material in memory of this process."""
from __future__ import annotations

import json
import os
import shlex
import subprocess
from typing import Any

from manifest_guard import BudgetLedger

ALLOWED_TX_TYPES = {
    "deploy_registry", "deploy_router", "authorize_attester", "register_payee",
    "approve_bounded", "pay_invoice", "grant_agent", "revoke_agent", "schedule_rotation",
}


class SignerBoundary:
    def __init__(self, manifest: dict[str, Any] | None, ledger: BudgetLedger | None):
        self.manifest = manifest
        self.ledger = ledger
        self.command = os.environ.get("PAYEELOCK_SIGN_COMMAND", "")

    @property
    def available(self) -> bool:
        return bool(self.command)

    def authorize(self, tx_type: str, to: str, estimated_gas_tqday: float,
                  transfer_tusd8: float = 0.0) -> tuple[bool, str]:
        """Validate request against manifest + ledger. Never signs itself."""
        if not self.manifest or not self.ledger:
            return False, "no approved manifest"
        if not self.manifest.get("approved"):
            return False, "manifest not approved by owner"
        if tx_type not in ALLOWED_TX_TYPES:
            return False, f"tx type not allowlisted: {tx_type}"
        if tx_type not in self.manifest.get("expected_transaction_types", []):
            return False, f"tx type not in approved manifest: {tx_type}"
        if to not in self.manifest.get("allowlisted_recipients", []):
            return False, "destination not allowlisted"
        err = self.ledger.check(tx_type, estimated_gas_tqday, transfer_tusd8)
        if err:
            return False, err
        if not self.command:
            return False, "no external signer configured (PAYEELOCK_SIGN_COMMAND)"
        return True, "authorized — external human-controlled signer required"

    def invoke_external_signer(self, request: dict[str, Any]) -> str:
        """Invoke the human-configured signer command with a validated request on stdin.
        NEVER logs the command or its output. Returns only the tx hash."""
        ok, _ = self.authorize(
            request.get("tx_type", ""), request.get("to", ""),
            float(request.get("estimated_gas_tqday", 0)),
            float(request.get("transfer_tusd8", 0)),
        )
        if not ok:
            raise PermissionError("signer request not authorized")
        payload = json.dumps(request)
        cp = subprocess.run(
            shlex.split(self.command), input=payload, text=True,
            capture_output=True, timeout=120, check=False,
        )
        if cp.returncode != 0:
            raise RuntimeError("external signer failed (details withheld)")
        out = cp.stdout.strip()
        if not (out.startswith("0x") and len(out) == 66):
            raise RuntimeError("external signer did not return a tx hash")
        return out
