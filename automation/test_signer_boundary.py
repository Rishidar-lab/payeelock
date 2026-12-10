"""PayeeLock — signer-boundary regression tests (synthetic addresses; no secrets).

Validates: chain 44005 only, approved manifest, allowlists, caps, no mainnet,
approval immutability, no secret in agent-visible output, and approval gate.
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "automation"))

from manifest_guard import CHAIN_ID, BudgetLedger, validate_manifest  # noqa: E402
from signer import SignerBoundary  # noqa: E402

A = "0x1111111111111111111111111111111111111111"
B = "0x2222222222222222222222222222222222222222"
USDT8 = "0x456569838f1d43009A91ebA4263147Afd7233483"

BASE = {
    "run_id": "synthetic-test", "git_commit": "d" * 40, "chain_id": CHAIN_ID,
    "rpc_url": "https://rpc-test.qday.info", "token_contract": USDT8,
    "deployer_address": A, "authorized_contracts": [B], "allowlisted_recipients": [B],
    "signer_roles": {"owner": A}, "max_transactions": 12, "max_total_gas_tqday": 0.05,
    "max_total_transfer_tusd8": 1.0, "max_single_transfer_tusd8": 2.5,
    "expected_transaction_types": ["pay_invoice", "approve_bounded"],
    "bytecode_hashes": {"PaymentRouter": "0x" + "a" * 64},
    "confirmation_policy": ">=1", "retry_policy": "safe", "timeout_policy": "bounded",
    "stop_conditions": ["any mismatch"], "approved": True,
}


class BoundaryTests(unittest.TestCase):
    def test_valid_manifest(self):
        self.assertEqual(validate_manifest(dict(BASE)), [])

    def test_mainnet_rejected(self):
        m = dict(BASE); m["chain_id"] = 1
        self.assertTrue(any("chain_id" in e for e in validate_manifest(m)))

    def test_wrong_testnet_chain_rejected(self):
        m = dict(BASE); m["chain_id"] = 44001  # QDay Origin testnet
        self.assertTrue(any("chain_id" in e for e in validate_manifest(m)))

    def test_unapproved_manifest_rejected(self):
        m = dict(BASE); m["approved"] = False
        s = SignerBoundary(m, BudgetLedger(m))
        ok, reason = s.authorize("pay_invoice", B, 0.001, 2.5)
        self.assertFalse(ok)
        self.assertIn("approved", reason)

    def test_cap_cannot_be_raised(self):
        m = dict(BASE); m["max_total_gas_tqday"] = 1.0
        self.assertTrue(any("gas cap" in e for e in validate_manifest(m)))
        m = dict(BASE); m["max_total_transfer_tusd8"] = 99
        self.assertTrue(any("transfer cap" in e for e in validate_manifest(m)))

    def test_no_signer_available_blocks(self):
        s = SignerBoundary(dict(BASE), BudgetLedger(dict(BASE)))
        ok, reason = s.authorize("pay_invoice", B, 0.001, 0.5)
        self.assertFalse(ok)
        self.assertIn("signer", reason)

    def test_unapproved_tx_type_rejected(self):
        s = SignerBoundary(dict(BASE), BudgetLedger(dict(BASE)))
        ok, _ = s.authorize("arbitrary_call", B, 0.001)
        self.assertFalse(ok)

    def test_unapproved_recipient_rejected(self):
        s = SignerBoundary(dict(BASE), BudgetLedger(dict(BASE)))
        ok, _ = s.authorize("pay_invoice", "0x" + "33" * 20, 0.001, 2.5)
        self.assertFalse(ok)

    def test_budget_ledger_caps(self):
        led = BudgetLedger(dict(BASE))
        self.assertIsNone(led.check("pay_invoice", 0.01, 0.5))
        led.commit(0.01, 0.5)
        self.assertIsNotNone(led.check("pay_invoice", 0.01, 0.6))  # aggregate transfer cap  # single/aggregate transfer cap
        led2 = BudgetLedger(dict(BASE))
        self.assertIsNotNone(led2.check("deploy_router", 0.06, 0))  # gas cap

    def test_no_secret_in_agent_visible_output(self):
        # Hermetic: point the helper at a throwaway dir so the result does not depend on
        # whether the owner has already provisioned the real test wallet on this host.
        with tempfile.TemporaryDirectory() as tmp:
            wallet_dir = Path(tmp) / "payeelock-test-wallet"
            cp = subprocess.run([sys.executable, str(ROOT / "automation" / "provision_test_wallet.py")],
                                capture_output=True, text=True, timeout=30, stdin=subprocess.DEVNULL,
                                env={**os.environ, "PAYEELOCK_WALLET_DIR": str(wallet_dir)})
            combined = cp.stdout + cp.stderr
            self.assertNotIn("PRIVATE KEY", combined.upper())
            self.assertIn("BLOCKED", combined)
            self.assertFalse(wallet_dir.exists())  # a non-TTY run must create nothing

    def test_execution_gate_without_manifest(self):
        cp = subprocess.run([str(ROOT / "scripts" / "payeelock-e2e.sh"), "--network", "aevum",
                             "--mode", "execute", "--run-id", "synthetic-gate"],
                            capture_output=True, text=True, timeout=60)
        self.assertIn("BLOCKED", cp.stdout + cp.stderr)

    def test_keystore_helper_uses_encryption(self):
        src = (ROOT / "automation" / "provision_test_wallet.py").read_text()
        self.assertIn("getpass", src)
        self.assertIn("Account.encrypt", src)
        self.assertIn("S_IRUSR | stat.S_IWUSR", src)  # 0600
        self.assertIn("0o700", src)
        self.assertNotIn("Account.create().key", src.replace("account.key", ""))


if __name__ == "__main__":
    unittest.main(verbosity=2)
