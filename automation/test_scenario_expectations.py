"""PayeeLock — harness scenario-expectation tests (offline; no chain, no keys).

Guards the 2026-11-30 defect: the negative cases C (amount tampering) and E (replay) used fixtures
that had expired, so they were rejected with ExpiredInvoice and still counted as "passing". A
negative case must now be rejected for its SPECIFIC reason, and fixtures must not be time-dependent.
"""
from __future__ import annotations

import json
import sys
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "automation"))

from runner import SCENARIOS, derive_case_invoices, evaluate_scenario  # noqa: E402

FIXTURES = ROOT / "agent" / "fixtures"
TEN_YEARS = 10 * 365 * 24 * 3600


def agent_result(status, stage, reason=None, failed=None):
    out = {"case": "X", "ok": status == "PASS", "status": status, "stage": stage}
    if reason is not None:
        out["revertReason"] = reason
    if failed is not None:
        out["failedChecks"] = failed
    return out


class ScenarioExpectationTests(unittest.TestCase):
    def test_expected_reasons_are_specific(self):
        self.assertEqual(SCENARIOS["C"]["reason"], "InvalidSignature")
        self.assertEqual(SCENARIOS["E"]["reason"], "InvoiceAlreadySettled")
        for case in "BCDE":
            self.assertTrue(SCENARIOS[case].get("reason") or SCENARIOS[case].get("check"), case)

    def test_right_reason_passes(self):
        self.assertTrue(evaluate_scenario(SCENARIOS["C"], agent_result("FAIL", "submit", "InvalidSignature"))[0])
        self.assertTrue(evaluate_scenario(SCENARIOS["E"], agent_result("FAIL", "submit", "InvoiceAlreadySettled"))[0])
        self.assertTrue(evaluate_scenario(SCENARIOS["A"], agent_result("PASS", "settled"))[0])

    def test_wrong_reason_rejection_fails(self):
        # The exact failure mode of the stale fixtures: rejected, but because the invoice expired.
        for case in ("C", "E"):
            ok, why = evaluate_scenario(SCENARIOS[case], agent_result("FAIL", "submit", "ExpiredInvoice"))
            self.assertFalse(ok, case)
            self.assertIn("wrong-reason", why)
        # C and E must not be interchangeable either.
        self.assertFalse(evaluate_scenario(SCENARIOS["C"], agent_result("FAIL", "submit", "InvoiceAlreadySettled"))[0])
        self.assertFalse(evaluate_scenario(SCENARIOS["E"], agent_result("FAIL", "submit", "InvalidSignature"))[0])

    def test_undecoded_or_missing_reason_fails(self):
        for reason in ("UNKNOWN", "NO_REVERT_ON_REPLAY", "", None):
            self.assertFalse(evaluate_scenario(SCENARIOS["C"], agent_result("FAIL", "submit", reason))[0], reason)
        self.assertFalse(evaluate_scenario(SCENARIOS["E"], None)[0])

    def test_wrong_stage_or_status_fails(self):
        # Rejected off-chain by the agent's own checks: the router never proved the property.
        self.assertFalse(evaluate_scenario(SCENARIOS["C"], agent_result("REJECT", "proposal", "InvalidSignature"))[0])
        # A negative case that settles is the worst outcome.
        self.assertFalse(evaluate_scenario(SCENARIOS["C"], agent_result("PASS", "settled"))[0])
        self.assertFalse(evaluate_scenario(SCENARIOS["A"], agent_result("FAIL", "submit", "InvalidSignature"))[0])

    def test_proposal_stage_check_must_match(self):
        self.assertTrue(evaluate_scenario(SCENARIOS["B"], agent_result("REJECT", "proposal", failed=["binding.payout == invoice.payout"]))[0])
        self.assertFalse(evaluate_scenario(SCENARIOS["B"], agent_result("REJECT", "proposal", failed=["binding.validUntil > now"]))[0])
        self.assertFalse(evaluate_scenario(SCENARIOS["D"], agent_result("REJECT", "proposal", "UNKNOWN", ["active binding exists"]))[0])

    def test_runtime_derivation(self):
        a = {"payeeId": "0x" + "11" * 32, "bindingVersion": 1, "payout": "0x" + "22" * 20, "token": "0x" + "33" * 20,
             "amount": 2_500_000, "payer": "0x" + "44" * 20, "invoiceRef": "0x" + "55" * 32,
             "expiry": 4102444800, "nonce": 9001, "signature": "0x" + "66" * 65}
        d = derive_case_invoices(a)
        self.assertEqual(set(d), set(SCENARIOS))
        self.assertEqual(d["A"], a)
        self.assertEqual(d["E"], a)  # replay = the very same signed invoice
        self.assertNotEqual(d["C"]["amount"], a["amount"])
        self.assertEqual({k: v for k, v in d["C"].items() if k != "amount"}, {k: v for k, v in a.items() if k != "amount"})
        self.assertNotEqual(d["B"]["payout"], a["payout"])
        self.assertNotEqual(d["D"]["payeeId"], a["payeeId"])
        for inv in d.values():  # tampering never re-signs and never touches the expiry
            self.assertEqual(inv["signature"], a["signature"])
            self.assertEqual(inv["expiry"], a["expiry"])


class CommittedFixtureTests(unittest.TestCase):
    """The committed agent/fixtures/*.json must not be time bombs."""

    def load(self, case):
        return json.loads((FIXTURES / f"invoice-{case}.json").read_text())

    def test_fixtures_do_not_expire(self):
        now = int(time.time())
        for case in "ABCDE":
            self.assertGreater(self.load(case)["expiry"], now + TEN_YEARS, f"invoice-{case}.json expiry is time-dependent")

    def test_fixtures_are_consistent_with_runtime_derivation(self):
        a = self.load("A")
        derived = derive_case_invoices(a)
        for case in "BCDE":
            self.assertEqual(self.load(case), derived[case], f"invoice-{case}.json is not derived from invoice-A.json")

    def test_generator_uses_fixed_expiry(self):
        src = (ROOT / "contracts" / "script" / "AgentSignInvoiceA.s.sol").read_text()
        self.assertIn("FIXTURE_EXPIRY = 4102444800", src)
        self.assertIn("expiry: FIXTURE_EXPIRY", src)
        self.assertNotIn("expiry: block.timestamp", src)
        self.assertEqual(self.load("A")["expiry"], 4102444800)


if __name__ == "__main__":
    unittest.main(verbosity=2)
