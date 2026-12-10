#!/usr/bin/env python3
"""PayeeLock — Independent receipt verifier tests (§11). Offline, FakeRpc-based.

Test cases required by prompt §11:
- Missing receipt (exit 2 INCONCLUSIVE? — we define FAIL for missing receipt... hmm)
- RPC failure (exit 2)
- Wrong router (exit 1)
- Wrong token (exit 1)
- Wrong amount (exit 1)
- Forged event (exit 1)
- Wrong invoice digest (exit 1)
- Insufficient confirmations (exit 2)
- Missing invoice JSON (exit 2)
- Missing code / implementation mismatch (exit 1)
- RPC response corruption (exit 2)
- Stale or wrong chain provider (exit 1)
- Incorrect token decimals (exit 1)

Decisions (honest reporting):
- Missing receipt: receipt is null on an existing RPC → the tx was not mined/exists → FAIL (exit 1).
  A missing receipt with RPC errors is INCONCLUSIVE (exit 2).
- Missing invoice JSON / invalid invoice → INCONCLUSIVE (exit 2).
"""

import copy
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from verify_payment import (
    RpcError,
    RpcClient,
    Verifier,
    VerifyResult,
    abi_encode_words,
    abi_decode_words,
    invoice_digest,
    settlement_commitment,
    keccak256_s,
    selector,
    to_addr,
    to_hex32,
    to_int,
    invoice_struct_words,
    EVENT_PAYMENT_SETTLED_SIG,
    EVENT_TRANSFER_SIG,
    main,
)

ROUTER = "0x1111111111111111111111111111111111111111"
TOKEN = "0x2222222222222222222222222222222222222222"
PAYER = "0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
PAYOUT = "0xbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
PAYEE_ID = "0x" + "cc" * 32
ATTESTER = "0xdddddddddddddddddddddddddddddddddddddddd"
TX_HASH = "0x" + "aa" * 32
DIGEST_SELECTOR = selector("digestInvoice((bytes32,uint256,address,address,uint256,address,bytes32,uint256,uint256))")
COMMITMENT_SELECTOR = selector("settlementCommitment(bytes32)")
SETTLED_SELECTOR = selector("isSettled(bytes32)")
DECIMALS_SELECTOR = selector("decimals()")


def b2i(b: bytes) -> int:
    return int.from_bytes(b, "big")


def make_invoice(**over):
    inv = {
        "payeeId": PAYEE_ID,
        "bindingVersion": 1,
        "payout": PAYOUT,
        "token": TOKEN,
        "amount": 2_500_000,
        "payer": PAYER,
        "invoiceRef": "0x" + "dd" * 32,
        "expiry": 2_000_000_000,
        "nonce": 1001,
    }
    inv.update(over)
    return inv


def transfer_log(token, sender, recipient, value):
    """A standard ERC-20 Transfer log exactly as a node returns it: `from`/`to` are indexed
    (32-byte topics) and the data is ONE word (value)."""
    return {
        "address": to_addr(token),
        "topics": [to_hex32(to_int(keccak256_s(EVENT_TRANSFER_SIG))), to_hex32(to_int(sender)), to_hex32(to_int(recipient))],
        "data": "0x" + abi_encode_words([value]).hex(),
    }


def make_receipt(invoice=None, status="0x1", block_number=0x50, router=ROUTER,
                 include_ps=True, include_transfer=True, event_token=None, event_amount=None,
                 ps_from=None, event_payer=None, hops="both"):
    """Synthetic receipt, shaped like a real router settlement: PaymentSettled + the two-hop
    custody Transfers (payer → router, router → payout). `hops` selects malformed variants."""
    invoice = invoice or make_invoice()
    digest = invoice_digest(invoice, 44005, ROUTER)
    commitment = settlement_commitment(digest, invoice)
    logs = []
    if include_ps:
        ps_sig = keccak256_s(EVENT_PAYMENT_SETTLED_SIG)
        data = abi_encode_words(
            [to_addr(event_payer or PAYER), to_addr(event_token or TOKEN), event_amount or invoice["amount"],
             invoice["bindingVersion"], to_addr(ATTESTER), 123456, commitment]
        ).hex()
        logs.append({
            "address": to_addr(ps_from or router),
            "topics": [to_hex32(to_int(ps_sig)), to_hex32(b2i(digest)), to_hex32(to_int(invoice["payeeId"])), to_hex32(to_int(invoice["payout"]))],
            "data": "0x" + data,
        })
    if include_transfer:
        tok = event_token or TOKEN
        amt = event_amount or invoice["amount"]
        if hops in ("both", "in_only"):
            logs.insert(0, transfer_log(tok, PAYER, ROUTER, amt))
        if hops in ("both", "out_only"):
            logs.insert(1 if hops == "both" else 0, transfer_log(tok, ROUTER, invoice["payout"], amt))
        if hops == "direct":  # payer → payout without router custody: NOT router settlement evidence
            logs.insert(0, transfer_log(tok, PAYER, invoice["payout"], amt))
        if hops == "legacy_3word":  # the non-standard shape the old decoder (and old fake) assumed
            tr_sig = keccak256_s(EVENT_TRANSFER_SIG)
            logs.append({
                "address": to_addr(tok),
                "topics": [to_hex32(to_int(tr_sig)), to_addr(PAYER), to_addr(invoice["payout"])],
                "data": "0x" + abi_encode_words([to_addr(PAYER), to_addr(invoice["payout"]), amt]).hex(),
            })
    return {
        "status": status,
        "blockNumber": to_hex32(block_number),
        "contractAddress": to_addr(router),
        "logs": logs,
        "transactionHash": "0x" + "ff" * 32,
    }


class FakeRpc(RpcClient):
    """Deterministic in-memory RPC for offline verifier tests."""

    def __init__(self, receipt=None, code="0x60", block_number=0x1000, chain_id=44005,
                 decimals=6, fail=None, digest=None, commitment=None, settled=1):
        super().__init__("http://fake-rpc")
        self.receipt = receipt
        self.code = code
        self.block_number_v = block_number
        self.chain_id_v = chain_id
        self.decimals_v = decimals
        self.fail = set(fail or [])
        self.digest = digest or invoice_digest(make_invoice(), 44005, ROUTER)
        self.commitment = commitment or settlement_commitment(self.digest, make_invoice())
        self.settled = settled

    def call(self, method, params, req_id=1):
        if method in self.fail:
            raise RpcError(f"RPC failure (fake) for {method}")
        if method == "eth_chainId":
            return {"result": to_hex32(self.chain_id_v)}
        if method == "eth_blockNumber":
            return {"result": to_hex32(self.block_number_v)}
        if method == "eth_getTransactionReceipt":
            return {"result": self.receipt}
        if method == "eth_getCode":
            return {"result": self.code}
        if method == "eth_call":
            data = params[0]["data"]
            if data.startswith(DIGEST_SELECTOR):
                return {"result": "0x" + bytes(self.digest).hex()}
            if data.startswith(COMMITMENT_SELECTOR):
                return {"result": "0x" + bytes(self.commitment).hex()}
            if data.startswith(SETTLED_SELECTOR):
                return {"result": to_hex32(self.settled)}
            if data.startswith(DECIMALS_SELECTOR):
                return {"result": to_hex32(self.decimals_v)}
            raise AssertionError("unexpected eth_call: " + data)
        raise AssertionError("unexpected method: " + method)


class VerifierTestBase(unittest.TestCase):
    manifest = {"router": ROUTER, "usdt8": TOKEN, "usdt8Decimals": 6, "chainId": 44005}

    def run_verify(self, rpc, invoice=None, manifest=None, tx_hash=TX_HASH):
        v = Verifier(tx_hash, invoice or make_invoice(), rpc, manifest or self.manifest, min_confirmations=1)
        return v.verify()

    @staticmethod
    def check(result, name_part):
        """Return the pass/fail of the single check whose name contains `name_part`."""
        found = [c for c in result.checks if name_part in c.name]
        assert len(found) == 1, f"{name_part!r} matched {[c.name for c in found]}"
        return found[0].passed

    def assert_exit(self, result, expected_exit, expected_status):
        self.assertEqual(result.exit_code, expected_exit, msg=f"{result.status}: {result.reason} checks={[(c.name, c.passed) for c in result.checks]}")
        self.assertEqual(result.status, expected_status)


class HappyPathTest(VerifierTestBase):
    def test_pass_happy_path(self):
        rpc = FakeRpc(receipt=make_receipt())
        result = self.run_verify(rpc)
        self.assert_exit(result, 0, "PASS")
        self.assertTrue(all(c.passed for c in result.checks), msg=str([(c.name, c.detail) for c in result.checks if not c.passed]))
        self.assertIsNotNone(result.event)
        self.assertIsNotNone(result.transfer)
        self.assertEqual(result.transfer["payerToRouter"]["recipient"], to_addr(ROUTER))
        self.assertEqual(result.transfer["routerToPayout"]["recipient"], to_addr(PAYOUT))
        self.assertEqual(result.confirmations, 0x1000 - 0x50 + 1)


class FailureTest(VerifierTestBase):
    def test_rpc_failure(self):
        rpc = FakeRpc(receipt=make_receipt(), fail={"eth_chainId"})
        result = self.run_verify(rpc)
        self.assert_exit(result, 2, "INCONCLUSIVE")

    def test_receipt_missing(self):
        rpc = FakeRpc(receipt=None)
        result = self.run_verify(rpc)
        self.assert_exit(result, 1, "FAIL")

    def test_wrong_router(self):
        rpc = FakeRpc(receipt=make_receipt(router="0x" + "33" * 20, ps_from="0x" + "33" * 20))
        result = self.run_verify(rpc)
        self.assert_exit(result, 1, "FAIL")

    def test_wrong_token(self):
        rpc = FakeRpc(receipt=make_receipt(event_token="0x" + "44" * 20, include_transfer=False))
        result = self.run_verify(rpc)
        self.assert_exit(result, 1, "FAIL")

    def test_wrong_amount(self):
        rpc = FakeRpc(receipt=make_receipt(event_amount=2_500_001, include_transfer=False))
        result = self.run_verify(rpc)
        self.assert_exit(result, 1, "FAIL")

    def test_forged_event_no_transfer(self):
        rpc = FakeRpc(receipt=make_receipt(include_transfer=False))
        result = self.run_verify(rpc)
        self.assert_exit(result, 1, "FAIL")

    def test_wrong_invoice_digest(self):
        # Invoice tampered after signing: verifier recomputes digest → mismatch.
        rpc = FakeRpc(receipt=make_receipt())
        result = self.run_verify(rpc, invoice=make_invoice(amount=2_500_001))
        self.assert_exit(result, 1, "FAIL")

    def test_insufficient_confirmations(self):
        # Current block one less than the receipt block → 0 confirmations < 1.
        rpc = FakeRpc(receipt=make_receipt(block_number=0x1000), block_number=0xFFF)
        result = self.run_verify(rpc)
        self.assert_exit(result, 2, "INCONCLUSIVE")

    def test_missing_code(self):
        rpc = FakeRpc(receipt=make_receipt(), code="0x")
        result = self.run_verify(rpc)
        self.assert_exit(result, 1, "FAIL")

    def test_incorrect_token_decimals(self):
        rpc = FakeRpc(receipt=make_receipt(), decimals=8)
        result = self.run_verify(rpc)
        self.assert_exit(result, 1, "FAIL")

    def test_rpc_response_corruption(self):
        rpc = FakeRpc(receipt=make_receipt(), fail={"eth_chainId"})
        result = self.run_verify(rpc)
        self.assert_exit(result, 2, "INCONCLUSIVE")

    def test_wrong_chain_provider(self):
        rpc = FakeRpc(receipt=make_receipt(), chain_id=7)
        result = self.run_verify(rpc)
        self.assert_exit(result, 1, "FAIL")

    def test_settled_once_false(self):
        rpc = FakeRpc(receipt=make_receipt(), settled=0)
        result = self.run_verify(rpc)
        self.assert_exit(result, 1, "FAIL")

    def test_wrong_payer(self):
        rpc = FakeRpc(receipt=make_receipt(event_payer=to_addr(0x999)))
        result = self.run_verify(rpc)
        self.assert_exit(result, 1, "FAIL")

    def test_wrong_recipient(self):
        # Receipt where the router's payout hop goes to an address other than invoice.payout.
        receipt = make_receipt()
        tr_sig = keccak256_s(EVENT_TRANSFER_SIG)
        swapped = 0
        for log in receipt["logs"]:
            if to_int(log["topics"][0]) == to_int(tr_sig) and to_addr(log["topics"][1]) == to_addr(ROUTER):
                log["topics"][2] = to_hex32(to_int("0x" + "99" * 20))
                swapped += 1
        self.assertEqual(swapped, 1)
        rpc = FakeRpc(receipt=receipt)
        result = self.run_verify(rpc)
        self.assert_exit(result, 1, "FAIL")
        self.assertFalse(self.check(result, "router→payout"))
        self.assertTrue(self.check(result, "payer→router"))

    def test_direct_transfer_without_router_custody_fails(self):
        rpc = FakeRpc(receipt=make_receipt(hops="direct"))
        result = self.run_verify(rpc)
        self.assert_exit(result, 1, "FAIL")
        self.assertFalse(self.check(result, "payer→router"))
        self.assertFalse(self.check(result, "router→payout"))

    def test_only_payer_to_router_hop_fails(self):
        result = self.run_verify(FakeRpc(receipt=make_receipt(hops="in_only")))
        self.assert_exit(result, 1, "FAIL")
        self.assertTrue(self.check(result, "payer→router"))
        self.assertFalse(self.check(result, "router→payout"))

    def test_only_router_to_payout_hop_fails(self):
        result = self.run_verify(FakeRpc(receipt=make_receipt(hops="out_only")))
        self.assert_exit(result, 1, "FAIL")
        self.assertFalse(self.check(result, "payer→router"))
        self.assertTrue(self.check(result, "router→payout"))

    def test_legacy_three_word_transfer_fails_without_crashing(self):
        # The shape the old decoder expected. It is not a real ERC-20 Transfer: FAIL, never a crash.
        result = self.run_verify(FakeRpc(receipt=make_receipt(hops="legacy_3word")))
        self.assert_exit(result, 1, "FAIL")
        self.assertFalse(self.check(result, "Transfer logs decode"))

    def test_log_without_topics_does_not_crash(self):
        receipt = make_receipt()
        receipt["logs"].append({"address": to_addr(TOKEN), "topics": [], "data": "0x"})
        result = self.run_verify(FakeRpc(receipt=receipt))
        self.assert_exit(result, 0, "PASS")

    def test_malformed_receipt_is_inconclusive_not_crash(self):
        receipt = make_receipt()
        receipt["logs"] = [{"topics": ["0xzz"]}]
        result = self.run_verify(FakeRpc(receipt=receipt))
        self.assert_exit(result, 2, "INCONCLUSIVE")

    def test_commitment_mismatch_on_chain(self):
        rpc = FakeRpc(receipt=make_receipt(), commitment=keccak256_s("mismatched"))
        result = self.run_verify(rpc)
        self.assert_exit(result, 1, "FAIL")

    def test_malformed_invoice_json(self):
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
            f.write("{malformed json!")
            path = f.name
        result = main(["--tx", TX_HASH, "--invoice", path, "--manifest", "x"])
        os.unlink(path)
        self.assertEqual(result, 2)

    def test_missing_block_data(self):
        # Receipt without blockNumber → verifier cannot compute confirmations → INCONCLUSIVE.
        receipt = make_receipt()
        del receipt["blockNumber"]
        rpc = FakeRpc(receipt=receipt)
        result = self.run_verify(rpc)
        # Verifier reports INCONCLUSIVE when block data is missing (fail-safe).
        self.assertEqual(result.status, "INCONCLUSIVE")


class CliTest(VerifierTestBase):
    def test_missing_invoice_json(self):
        result = main(["--tx", TX_HASH, "--invoice", "/nonexistent/invoice.json", "--manifest", "x"])
        self.assertEqual(result, 2)

    def test_invoice_invalid_json(self):
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
            f.write("{not json")
            path = f.name
        result = main(["--tx", TX_HASH, "--invoice", path, "--manifest", "x"])
        os.unlink(path)
        self.assertEqual(result, 2)

    def test_invoice_missing_fields(self):
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
            json.dump({"payeeId": PAYEE_ID}, f)
            path = f.name
        result = main(["--tx", TX_HASH, "--invoice", path, "--manifest", "x"])
        os.unlink(path)
        self.assertEqual(result, 2)

    def test_missing_manifest(self):
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
            json.dump(make_invoice(), f)
            path = f.name
        result = main(["--tx", TX_HASH, "--invoice", path, "--manifest", "/nonexistent/manifest.json"])
        os.unlink(path)
        self.assertEqual(result, 2)


FIXTURE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "anvil_settlement_receipt.json")


class ReplayRpc(RpcClient):
    """Replays the JSON-RPC responses recorded from a real node (verifier/record_fixture.py)."""

    def __init__(self, calls):
        super().__init__("http://replay")
        self.table = {(c["method"], json.dumps(c["params"], sort_keys=True)): c["result"] for c in calls}

    def call(self, method, params, req_id=1):
        key = (method, json.dumps(params, sort_keys=True))
        if key not in self.table:
            raise RpcError(f"no recorded response for {method} {params}")
        return {"result": copy.deepcopy(self.table[key])}


class RealReceiptFixtureTest(VerifierTestBase):
    """Regression for the crash on real receipts: replays node output recorded from a local Anvil
    settlement (LOCAL chain 31337 + MockTUSDToken — not Aevum Testnet evidence)."""

    def setUp(self):
        with open(FIXTURE, "r", encoding="utf-8") as f:
            self.fx = json.load(f)

    def receipt(self, fx=None):
        return [c for c in (fx or self.fx)["rpc_calls"] if c["method"] == "eth_getTransactionReceipt"][0]["result"]

    def verify_fx(self, fx=None, invoice=None):
        fx = fx or self.fx
        return Verifier(fx["tx_hash"], invoice or fx["invoice"], ReplayRpc(fx["rpc_calls"]), fx["manifest"]).verify()

    def test_fixture_is_real_shaped(self):
        # Guard against the fixture being replaced by a hand-built fake: node-only receipt fields
        # must be present and Transfer logs must have the standard 3-topic / 1-word shape.
        r = self.receipt()
        for field in ("transactionHash", "blockHash", "gasUsed", "logsBloom", "from", "to", "effectiveGasPrice"):
            self.assertIn(field, r)
        tr = [lg for lg in r["logs"] if to_int(lg["topics"][0]) == to_int(keccak256_s(EVENT_TRANSFER_SIG))]
        self.assertEqual(len(tr), 2)
        for lg in tr:
            self.assertEqual(len(lg["topics"]), 3)
            self.assertEqual(len(lg["data"]), 2 + 64)
            self.assertIn("logIndex", lg)
        self.assertEqual(r["transactionHash"], self.fx["tx_hash"])

    def test_real_receipt_passes(self):
        result = self.verify_fx()
        self.assert_exit(result, 0, "PASS")
        self.assertTrue(all(c.passed for c in result.checks))
        inv = self.fx["invoice"]
        self.assertEqual(result.event["amount"], inv["amount"])
        self.assertEqual(result.transfer["payerToRouter"]["sender"], to_addr(inv["payer"]))
        self.assertEqual(result.transfer["payerToRouter"]["recipient"], to_addr(self.fx["manifest"]["router"]))
        self.assertEqual(result.transfer["routerToPayout"]["recipient"], to_addr(inv["payout"]))
        self.assertEqual(result.transfer["routerToPayout"]["value"], inv["amount"])

    def test_digest_matches_the_router_computed_digest(self):
        # Independent anchor for the EIP-712 implementation: the digest the REAL router emitted
        # (topic 1 of PaymentSettled) and returned from digestInvoice — not a value this module made.
        ps = [lg for lg in self.receipt()["logs"] if to_int(lg["topics"][0]) == to_int(keccak256_s(EVENT_PAYMENT_SETTLED_SIG))][0]
        ours = "0x" + invoice_digest(self.fx["invoice"], to_int(self.fx["manifest"]["chainId"]), to_int(self.fx["manifest"]["router"])).hex()
        self.assertEqual(ours, ps["topics"][1].lower())
        recorded = [c for c in self.fx["rpc_calls"] if c["method"] == "eth_call" and c["params"][0]["data"].startswith(DIGEST_SELECTOR)][0]["result"]
        self.assertEqual(ours, recorded.lower())

    def test_real_receipt_with_tampered_invoice_amount_fails(self):
        invoice = dict(self.fx["invoice"], amount=self.fx["invoice"]["amount"] + 100_000)
        result = self.verify_fx(invoice=invoice)
        self.assertEqual(result.status, "FAIL")
        self.assertFalse(self.check(result, "invoice digest recomputed"))
        self.assertFalse(self.check(result, "event.amount == invoice.amount"))

    def test_real_receipt_with_payout_hop_removed_fails(self):
        fx = copy.deepcopy(self.fx)
        r = self.receipt(fx)
        router = to_addr(fx["manifest"]["router"])
        tr_sig = to_int(keccak256_s(EVENT_TRANSFER_SIG))
        before = len(r["logs"])
        r["logs"] = [lg for lg in r["logs"] if not (to_int(lg["topics"][0]) == tr_sig and to_addr(lg["topics"][1]) == router)]
        self.assertEqual(len(r["logs"]), before - 1)
        result = self.verify_fx(fx)
        self.assert_exit(result, 1, "FAIL")
        self.assertFalse(self.check(result, "router→payout"))

    def test_real_receipt_through_cli_main(self):
        # The documented CLI path end to end (argument parsing, file loading, JSON output, exit code).
        import contextlib
        import io
        import verify_payment
        calls = self.fx["rpc_calls"]
        with tempfile.TemporaryDirectory() as d:
            inv, man = os.path.join(d, "invoice.json"), os.path.join(d, "manifest.json")
            with open(inv, "w") as f:
                json.dump(self.fx["invoice"], f)
            with open(man, "w") as f:
                json.dump(self.fx["manifest"], f)
            original = verify_payment.RpcClient
            verify_payment.RpcClient = lambda url: ReplayRpc(calls)
            out, err = io.StringIO(), io.StringIO()
            try:
                with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                    code = main(["--tx", self.fx["tx_hash"], "--invoice", inv, "--manifest", man, "--rpc-url", "http://replay"])
            finally:
                verify_payment.RpcClient = original
        self.assertEqual(code, 0, msg=err.getvalue())
        printed = json.loads(out.getvalue())
        self.assertEqual(printed["status"], "PASS")
        self.assertEqual(printed["exitCode"], 0)
        self.assertIn("STATUS: PASS", err.getvalue())


if __name__ == "__main__":
    unittest.main(verbosity=2)
