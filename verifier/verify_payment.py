#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""PayeeLock — Independent receipt verifier (Aevum Builder Challenge #1 §11).

Verifies an on-chain PaymentSettled event for an invoice against the actual
transaction receipt, independent of the router's own view where practical.

Usage:
    python3 verify_payment.py --tx <tx-hash> --invoice <invoice.json> [options]
    verify-payment --tx <tx-hash> --invoice <invoice.json> [options]

Options:
    --tx <hash>                 Settlement transaction hash (required).
    --invoice <file>            Invoice JSON file (required).
    --rpc-url <url>             RPC URL (default: https://rpc-test.qday.info).
    --manifest <file>           Deployment manifest (default: deployments/aevum-testnet-manifest.json).
    --min-confirmations <n>     Minimum confirmations to accept (default: 1).
    --json / --no-json          Print JSON result (default: --json).

Exit codes (§11):
    0 = PASS
    1 = FAIL
    2 = INCONCLUSIVE  (never prints PASS)

Output: JSON result object on stdout; readable terminal summary on stderr.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import urllib.request

from Crypto.Hash import keccak as _keccak

# ────────────────────────────────────────────────────────────────────────────
# Constants (§9, §10, §11)
# ────────────────────────────────────────────────────────────────────────────

EVM_TO_EXIT = {"PASS": 0, "FAIL": 1, "INCONCLUSIVE": 2}

# ABI/keccak constants
ZERO_ADDR = "0x0000000000000000000000000000000000000000"

EVENT_PAYMENT_SETTLED_SIG = (
    "PaymentSettled(bytes32,bytes32,address,address,address,uint256,uint256,address,uint256,bytes32)"
)
EVENT_TRANSFER_SIG = "Transfer(address,address,uint256)"


def keccak256(data: bytes) -> bytes:
    h = _keccak.new(digest_bits=256)
    h.update(data)
    return h.digest()


def keccak256_s(data: str) -> bytes:
    return keccak256(data.encode("utf-8"))


def to_int(x) -> int:
    """Normalize hex/decimal string, bytes, or int to int (0x hex or decimal)."""
    if isinstance(x, bool):
        return int(x)
    if isinstance(x, int):
        return x
    if isinstance(x, (bytes, bytearray)):
        return int.from_bytes(bytes(x), "big")
    s = str(x).strip()
    if s.lower().startswith("0x"):
        return int(s, 16)
    return int(s)


def to_hex32(x: int) -> str:
    """Int to 32-byte hex (lowercase with 0x)."""
    return "0x" + format(x, "064x")


def to_addr(x) -> str:
    return "0x" + format(to_int(x), "040x")


def abi_encode_words(words) -> bytes:
    """Static ABI encode of 32-byte words (each word as int/bytes/str hex)."""
    out = b""
    for w in words:
        if isinstance(w, int):
            out += w.to_bytes(32, "big")
        elif isinstance(w, bytes):
            if len(w) != 32:
                raise ValueError(f"word must be 32 bytes, got {len(w)}")
            out += w
        elif isinstance(w, str):
            b = bytes.fromhex(w[2:] if w.startswith("0x") else w)
            if len(b) < 32:
                b = b"\x00" * (32 - len(b)) + b
            if len(b) != 32:
                raise ValueError(f"word must be 32 bytes, got {len(b)}")
            out += b
        else:
            raise TypeError(f"unsupported word type {type(w)}")
    return out


def abi_decode_words(data: bytes, count: int):
    if len(data) != count * 32:
        raise ValueError(f"unexpected ABI data length: {len(data)} (expected {count * 32})")
    return [int.from_bytes(data[i * 32 : (i + 1) * 32], "big") for i in range(count)]


def selector(sig: str) -> str:
    return "0x" + keccak256_s(sig).hex()[:8]


# PaymentRouter Invoice struct (§7): payeeId, bindingVersion, payout, token, amount, payer, invoiceRef, expiry, nonce
INVOICE_TYPE_STRING = (
    "Invoice(bytes32 payeeId,uint256 bindingVersion,address payout,address token,uint256 amount,"
    "address payer,bytes32 invoiceRef,uint256 expiry,uint256 nonce)"
)
DOMAIN_TYPE_HASH = keccak256_s("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)")


# ────────────────────────────────────────────────────────────────────────────
# RPC client
# ────────────────────────────────────────────────────────────────────────────


class RpcError(Exception):
    """Raised when the RPC transport fails or returns an error/malformed response."""


class RpcClient:
    def __init__(self, url: str, timeout: int = 20):
        self.url = url
        self.timeout = timeout

    def call(self, method: str, params: list, req_id=1) -> dict:
        body = json.dumps({"jsonrpc": "2.0", "method": method, "params": params, "id": req_id}).encode()
        req = urllib.request.Request(
            self.url,
            data=body,
            headers={"Content-Type": "application/json", "User-Agent": "PayeeLock-verifier/1.0"},
        )
        try:
            with urllib.request.urlopen(req, timeout=self.timeout) as r:
                raw = r.read()
        except Exception as e:  # network, timeout, HTTP error, etc.
            raise RpcError(f"RPC request failed: {e}") from e
        try:
            result = json.loads(raw.decode("utf-8"))
        except Exception as e:
            raise RpcError(f"RPC response is not valid JSON: {e!r}") from e
        if not isinstance(result, dict):
            raise RpcError("RPC response is not a JSON object")
        if "error" in result and result["error"] is not None:
            raise RpcError(f"RPC error: {result['error']}")
        if "result" not in result:
            raise RpcError("RPC response missing result")
        return result

    # Typed helpers
    def chain_id(self) -> int:
        return to_int(self.call("eth_chainId", [])["result"])

    def block_number(self) -> int:
        return to_int(self.call("eth_blockNumber", [])["result"])

    def get_transaction_receipt(self, tx_hash: str):
        return self.call("eth_getTransactionReceipt", [tx_hash])["result"]

    def get_code(self, address: str) -> str:
        return self.call("eth_getCode", [to_addr(address), "latest"])["result"]

    def eth_call(self, to: str, data: str) -> str:
        res = self.call("eth_call", [{"to": to_addr(to), "data": data}, "latest"])
        return res["result"]


# ────────────────────────────────────────────────────────────────────────────
# EIP-712 / digest computation (mirrors PaymentRouter._digestInvoice, §9)
# ────────────────────────────────────────────────────────────────────────────


def invoice_struct_words(invoice: dict) -> list[int]:
    return [
        to_int(invoice["payeeId"]),
        to_int(invoice["bindingVersion"]),
        to_int(invoice["payout"]),
        to_int(invoice["token"]),
        to_int(invoice["amount"]),
        to_int(invoice["payer"]),
        to_int(invoice["invoiceRef"]),
        to_int(invoice["expiry"]),
        to_int(invoice["nonce"]),
    ]


def eip712_domain_separator(chain_id: int, router: str) -> bytes:
    return keccak256(
        abi_encode_words(
            [
                DOMAIN_TYPE_HASH,
                keccak256_s("PayeeLock"),  # name
                keccak256_s("2"),  # version
                chain_id,  # chainId
                to_int(router),  # verifyingContract
            ]
        )
    )


def invoice_digest(invoice: dict, chain_id: int, router: str) -> bytes:
    struct_hash = keccak256(abi_encode_words([keccak256_s(INVOICE_TYPE_STRING)] + invoice_struct_words(invoice)))
    # EIP-712: keccak256("\x19\x01" ‖ domainSeparator ‖ structHash) — the prefix is exactly TWO bytes.
    # (It was previously ABI-encoded as a 32-byte word, so the recomputed digest never matched a real
    # router digest; the offline tests did not notice because their fake used the same function.)
    return keccak256(b"\x19\x01" + eip712_domain_separator(chain_id, router) + struct_hash)


def settlement_commitment(digest: bytes, invoice: dict) -> bytes:
    # Mirrors PaymentRouter._settle: keccak256(abi.encode(digest, payeeId, bindingVersion, payout, token, amount, payer))
    return keccak256(
        abi_encode_words(
            [
                to_int(digest),
                to_int(invoice["payeeId"]),
                to_int(invoice["bindingVersion"]),
                to_int(invoice["payout"]),
                to_int(invoice["token"]),
                to_int(invoice["amount"]),
                to_int(invoice["payer"]),
            ]
        )
    )


# ────────────────────────────────────────────────────────────────────────────
# Verifier
# ────────────────────────────────────────────────────────────────────────────


class Check:
    def __init__(self, name: str, passed: bool, detail: str = ""):
        self.name = name
        self.passed = bool(passed)
        self.detail = detail

    def ok(self, name: str, detail: str = ""):
        return Check(name, True, detail)

    def fail(self, name: str, detail: str = ""):
        return Check(name, False, detail)


class VerifyResult:
    def __init__(
        self,
        status: str,
        reason: str = "",
        checks=None,
        receipt=None,
        event=None,
        transfer=None,
        rpc=None,
        confirmations=None,
        tx_hash=None,
    ):
        self.status = status
        self.reason = reason
        self.checks = checks or []
        self.receipt = receipt
        self.event = event
        self.transfer = transfer
        self.rpc = rpc or {}
        self.confirmations = confirmations
        self.tx_hash = tx_hash
        self.exit_code = EVM_TO_EXIT[status]

    def to_json(self) -> dict:
        def ser(x):
            if isinstance(x, (bytes, bytearray)):
                return "0x" + bytes(x).hex()
            return x

        return {
            "status": self.status,
            "exitCode": self.exit_code,
            "reason": self.reason,
            "txHash": self.tx_hash,
            "receipt": ser(self.receipt) if isinstance(self.receipt, dict) else self.receipt,
            "event": ser(self.event),
            "transfer": ser(self.transfer),
            "rpc": self.rpc,
            "confirmations": self.confirmations,
            "checks": [{"name": c.name, "passed": c.passed, "detail": c.detail} for c in self.checks],
        }

    def summary_lines(self) -> list:
        lines = []
        lines.append(f"PayeeLock receipt verifier — tx: {self.tx_hash}")
        if self.rpc:
            lines.append(f"RPC chainId: {self.rpc.get('chainId')}, block: {self.rpc.get('blockNumber')}")
        if self.receipt:
            lines.append(f"receipt status: {self.receipt.get('status')}, blockNumber: {self.receipt.get('blockNumber')}")
        lines.append(f"confirmations: {self.confirmations}")
        for c in self.checks:
            mark = "PASS" if c.passed else "FAIL"
            lines.append(f"  [{mark}] {c.name}" + (f" — {c.detail}" if c.detail else ""))
        lines.append(f"STATUS: {self.status} — exit code: {self.exit_code} ({self.reason})")
        return lines


class Verifier:
    """Independent receipt verification engine (§11)."""

    def __init__(self, tx_hash: str, invoice: dict, rpc: RpcClient, manifest: dict, min_confirmations: int = 1):
        self.tx_hash = tx_hash
        self.invoice = invoice
        self.rpc = rpc
        self.manifest = manifest
        self.min_confirmations = min_confirmations
        self.checks: list[Check] = []

    def _check(self, name, passed, detail=""):
        c = Check(name, passed, detail)
        self.checks.append(c)
        return c

    # ── helpers ─────────────────────────────────────────────────────────────
    def _router(self) -> int:
        return to_int(self.manifest["router"])

    def _token(self) -> int:
        return to_int(self.manifest["usdt8"])

    def _decode_event_log(self, log: dict) -> dict:
        topics = [to_int(t) for t in log["topics"]]
        data = log.get("data", "0x")
        # PaymentSettled(bytes32 indexed digest, bytes32 indexed payeeId, address indexed payout,
        #               address payer, address token, uint256 amount, uint256 bindingVersion,
        #               address attester, uint256 settledAt, bytes32 settlementCommitment)
        words = abi_decode_words(bytes.fromhex(data[2:]) if data.startswith("0x") else bytes.fromhex(data), 7)
        return {
            "invoiceDigest": to_hex32(topics[1]),
            "payeeId": to_hex32(topics[2]),
            "payout": to_addr(topics[3]),
            "payer": to_addr(words[0]),
            "token": to_addr(words[1]),
            "amount": words[2],
            "bindingVersion": words[3],
            "attester": to_addr(words[4]),
            "settledAt": words[5],
            "settlementCommitment": to_hex32(words[6]),
            "address": to_addr(log["address"]),
        }

    def _decode_transfer_log(self, log: dict) -> dict:
        """Decode a standard ERC-20 `Transfer(address indexed from, address indexed to, uint256 value)`.

        A real receipt carries `from`/`to` as indexed TOPICS and exactly ONE data word (value).
        (The previous decoder expected three data words and raised on every real receipt.)
        Raises ValueError for any other shape (e.g. ERC-721 Transfer with 4 topics)."""
        topics = log.get("topics") or []
        if len(topics) != 3:
            raise ValueError(f"unexpected Transfer topic count: {len(topics)} (expected 3)")
        data = log.get("data", "0x") or "0x"
        words = abi_decode_words(bytes.fromhex(data[2:]) if data.startswith("0x") else bytes.fromhex(data), 1)
        return {
            "sender": to_addr(topics[1]),
            "recipient": to_addr(topics[2]),
            "value": words[0],
            "address": to_addr(log["address"]),
        }

    @staticmethod
    def _topic0(log: dict):
        topics = log.get("topics") or []
        return to_int(topics[0]) if topics else None

    # ── main flow ───────────────────────────────────────────────────────────
    def verify(self) -> VerifyResult:
        """Never raises and never reports PASS on missing/undecodable evidence (§11)."""
        try:
            return self._verify()
        except RpcError as e:
            return VerifyResult("INCONCLUSIVE", f"RPC failure: {e}", checks=self.checks, tx_hash=self.tx_hash)
        except Exception as e:  # malformed receipt/log shapes must not crash the CLI
            return VerifyResult(
                "INCONCLUSIVE",
                f"verifier could not process the evidence ({type(e).__name__}: {e})",
                checks=self.checks,
                tx_hash=self.tx_hash,
            )

    def _verify(self) -> VerifyResult:
        tx_hash = self.tx_hash
        # 1. RPC chain checks (§11: stale/wrong chain provider).
        try:
            chain_id = self.rpc.chain_id()
        except RpcError as e:
            return VerifyResult("INCONCLUSIVE", f"RPC failure (chainId): {e}", checks=self.checks, tx_hash=tx_hash)
        expected_chain = to_int(self.manifest.get("chainId", 44005))
        rpc_chain_ok = self._check("chainId matches manifest", chain_id == expected_chain, f"rpc={chain_id} manifest={expected_chain}")

        # 2. Receipt (§10: validating receipt).
        try:
            receipt = self.rpc.get_transaction_receipt(tx_hash)
        except RpcError as e:
            return VerifyResult("INCONCLUSIVE", f"RPC failure (receipt): {e}", checks=self.checks, tx_hash=tx_hash)
        if receipt is None:
            return VerifyResult("FAIL", f"receipt not found for tx {tx_hash}", checks=self.checks, tx_hash=tx_hash)
        receipt = {k: v for k, v in receipt.items() if v is not None}
        self._check("receipt exists", True, f"block {receipt.get('blockNumber')}")
        status_raw = receipt.get("status")
        self._check("transaction status is success", status_raw is not None and to_int(status_raw) == 1, f"status={status_raw}")

        # 3. Emitting contract: PaymentSettled must come from the expected router (§10).
        logs = receipt.get("logs", []) or []
        ps_sig = keccak256_s(EVENT_PAYMENT_SETTLED_SIG)
        router = self._router()
        settlement_logs = [lg for lg in logs if self._topic0(lg) == to_int(ps_sig)]
        self._check(
            "PaymentSettled logs emitted",
            len(settlement_logs) >= 1,
            f"count={len(settlement_logs)}",
        )
        for lg in settlement_logs:
            self._check(
                "PaymentSettled emitted by expected router (no look-alike address)",
                to_addr(lg["address"]) == to_addr(router),
                f"event.address={to_addr(lg['address'])} expected={to_addr(router)}",
            )

        # 4. Router code present (§11: missing code / implementation mismatch).
        try:
            router_code = self.rpc.get_code(router)
        except RpcError as e:
            return VerifyResult("INCONCLUSIVE", f"RPC failure (getCode): {e}", checks=self.checks, tx_hash=tx_hash)
        self._check("router code present (implementation present on-chain)", router_code not in ("0x", "", None), f"len={len(router_code or '0x') - 2}")

        # 5. Confirmations (§11: missing block data → INCONCLUSIVE, never PASS).
        block_number = receipt.get("blockNumber")
        if block_number is None:
            return VerifyResult("INCONCLUSIVE", "receipt missing blockNumber", checks=self.checks, receipt=receipt, tx_hash=tx_hash)
        try:
            current_block = self.rpc.block_number()
        except RpcError as e:
            return VerifyResult("INCONCLUSIVE", f"RPC failure (blockNumber): {e}", checks=self.checks, tx_hash=tx_hash)
        confirmations = current_block - to_int(block_number) + 1
        self._check(
            f"confirmations >= {self.min_confirmations}",
            confirmations >= self.min_confirmations,
            f"current={current_block} block={receipt['blockNumber']} confirmations={confirmations}",
        )
        if confirmations < self.min_confirmations:
            # §11: insufficient confirmations → INCONCLUSIVE (never PASS).
            return VerifyResult(
                status="INCONCLUSIVE",
                reason=f"insufficient confirmations: {confirmations} < {self.min_confirmations}",
                checks=self.checks,
                receipt=receipt,
                rpc={"chainId": chain_id, "blockNumber": current_block},
                confirmations=confirmations,
                tx_hash=tx_hash,
            )

        # 6. Decode the PaymentSettled event (§10: correct event arguments).
        event = None
        if settlement_logs:
            try:
                event = self._decode_event_log(settlement_logs[0])
                self._check("PaymentSettled data decodes (7 static words)", True)
            except Exception as e:
                event = None
                self._check("PaymentSettled data decodes (7 static words)", False, str(e))

        if event is None:
            return VerifyResult("FAIL", "no decodable PaymentSettled event", checks=self.checks, receipt=receipt, tx_hash=tx_hash, confirmations=confirmations, rpc={"chainId": chain_id, "blockNumber": current_block})

        # 7. Validate event vs invoice (§11: correct digest/version/payout/payer/token/amount).
        digest = invoice_digest(self.invoice, chain_id, router)
        digest_hex = "0x" + bytes(digest).hex()
        self._check("invoice digest recomputed (EIP-712, §9)", event["invoiceDigest"].lower() == digest_hex.lower(), f"event={event['invoiceDigest']}")

        # Cross-check with router's own digestInvoice via eth_call.
        try:
            router_digest_hex = self.rpc.eth_call(router, selector("digestInvoice((bytes32,uint256,address,address,uint256,address,bytes32,uint256,uint256))") + abi_encode_words(invoice_struct_words(self.invoice)).hex())
            self._check("router.digestInvoice(invoice) == manual digest", router_digest_hex.lower() == digest_hex.lower(), f"router={router_digest_hex}")
        except RpcError as e:
            self._check("router.digestInvoice(invoice) == manual digest", False, f"eth_call failed: {e}")

        invoice_payee_id = to_hex32(to_int(self.invoice["payeeId"]))
        self._check("event.payeeId == invoice.payeeId", event["payeeId"].lower() == invoice_payee_id.lower(), f"event={event['payeeId']} invoice={invoice_payee_id}")
        self._check("event.payout == invoice.payout", event["payout"].lower() == to_addr(self.invoice["payout"]).lower(), f"event={event['payout']} invoice={to_addr(self.invoice['payout'])}")
        self._check("event.payer == invoice.payer", event["payer"].lower() == to_addr(self.invoice["payer"]).lower(), f"event={event['payer']} invoice={to_addr(self.invoice['payer'])}")
        self._check("event.token == invoice.token", event["token"].lower() == to_addr(self.invoice["token"]).lower(), f"event={event['token']} invoice={to_addr(self.invoice['token'])}")
        self._check("event.bindingVersion == invoice.bindingVersion", event["bindingVersion"] == to_int(self.invoice["bindingVersion"]), f"event={event['bindingVersion']} invoice={to_int(self.invoice['bindingVersion'])}")
        self._check("event.amount == invoice.amount", event["amount"] == to_int(self.invoice["amount"]), f"event={event['amount']} invoice={to_int(self.invoice['amount'])}")

        # 8. Settlement commitment (§10).
        expected_commitment = settlement_commitment(digest, self.invoice)
        self._check(
            "event.settlementCommitment matches recomputed formula",
            event["settlementCommitment"].lower() == "0x" + bytes(expected_commitment).hex().lower(),
            f"event={event['settlementCommitment']} expected={'0x' + bytes(expected_commitment).hex()}",
        )
        # Cross-check with router storage.
        try:
            stored = self.rpc.eth_call(router, selector("settlementCommitment(bytes32)") + digest.hex())
            self._check(
                "router.settlementCommitment(digest) == event commitment",
                stored.lower() == event["settlementCommitment"].lower(),
                f"stored={stored}",
            )
        except RpcError as e:
            self._check("router.settlementCommitment(digest) == event commitment", False, f"eth_call failed: {e}")

        # 9. Token: official tUSD8 + decimals (§11: incorrect token decimals).
        token_ok = event["token"].lower() == to_addr(self.invoice["token"]).lower() == to_addr(self._token()).lower()
        self._check("token == invoice.token == manifest tUSD8", token_ok, f"event={event['token']} manifest={to_addr(self._token())}")
        try:
            dec_res = self.rpc.eth_call(event["token"], selector("decimals()"))
            decimals = to_int(dec_res)
            self._check("token decimals == manifest (6)", decimals == to_int(self.manifest.get("usdt8Decimals", 6)), f"decimals={decimals}")
        except RpcError as e:
            self._check("token decimals == manifest (6)", False, f"eth_call failed: {e}")

        # 10. Transfer evidence (§11: forged event, wrong Transfer). The router takes custody and pays
        #     out in the same transaction (§7 step 13, INV-C1), so a genuine settlement receipt holds
        #     TWO official-token Transfer logs: payer → router and router → payout, each for the exact
        #     amount. A single direct payer → payout Transfer is NOT router settlement evidence.
        transfer_sig = to_int(keccak256_s(EVENT_TRANSFER_SIG))
        router_addr = to_addr(router)
        hops = []
        undecodable = 0
        for lg in logs:
            if self._topic0(lg) != transfer_sig:
                continue
            if to_addr(lg["address"]) != to_addr(event["token"]):
                continue
            try:
                hops.append(self._decode_transfer_log(lg))
            except (ValueError, KeyError, TypeError):
                undecodable += 1
        self._check(
            "official tUSD8 Transfer logs decode (2 indexed topics + 1 data word)",
            undecodable == 0,
            f"decoded={len(hops)} undecodable={undecodable}",
        )

        def _hop(sender: str, recipient: str):
            for t in hops:
                if t["sender"].lower() == sender.lower() and t["recipient"].lower() == recipient.lower() and t["value"] == event["amount"]:
                    return t
            return None

        hop_in = _hop(event["payer"], router_addr)
        hop_out = _hop(router_addr, event["payout"])
        self._check(
            "official tUSD8 Transfer evidence (payer→router, exact amount) present in receipt",
            hop_in is not None,
            f"token={to_addr(event['token'])} transfers={len(hops)}",
        )
        self._check(
            "official tUSD8 Transfer evidence (router→payout, exact amount) present in receipt",
            hop_out is not None,
            f"token={to_addr(event['token'])} transfers={len(hops)}",
        )
        transfer_evidence = {"payerToRouter": hop_in, "routerToPayout": hop_out} if (hop_in and hop_out) else None

        # 11. Settlement commitment recorded (§10: settlement commitment).
        try:
            is_settled = self.rpc.eth_call(router, selector("isSettled(bytes32)") + digest.hex())
            self._check("router.isSettled(digest) == true", to_int(is_settled) == 1, f"result={is_settled}")
        except RpcError as e:
            self._check("router.isSettled(digest) == true", False, f"eth_call failed: {e}")

        # 12. Summary status.
        failed = [c for c in self.checks if not c.passed]
        status = "PASS" if not failed else "FAIL"
        reason = ""
        if failed:
            reason = f"failed checks: {', '.join(c.name for c in failed[:3])}" + ("..." if len(failed) > 3 else "")
        return VerifyResult(
            status=status,
            reason=reason,
            checks=self.checks,
            receipt=receipt,
            event=event,
            transfer=transfer_evidence,
            rpc={"chainId": chain_id, "blockNumber": current_block},
            confirmations=confirmations,
            tx_hash=tx_hash,
        )


# ────────────────────────────────────────────────────────────────────────────
# CLI
# ────────────────────────────────────────────────────────────────────────────


def load_invoice(path: str) -> dict:
    with open(path, "r", encoding="utf-8") as f:
        inv = json.load(f)
    # Validate required fields (§11: missing invoice JSON).
    required = ["payeeId", "bindingVersion", "payout", "token", "amount", "payer", "invoiceRef", "expiry", "nonce"]
    missing = [k for k in required if k not in inv]
    if missing:
        raise ValueError(f"invoice missing required fields: {missing}")
    return inv


def load_manifest(path: str) -> dict:
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(prog="verify-payment", description="PayeeLock independent receipt verifier (§11)")
    parser.add_argument("--tx", required=True, help="settlement transaction hash")
    parser.add_argument("--invoice", required=True, help="invoice JSON file")
    parser.add_argument("--rpc-url", default="https://rpc-test.qday.info")
    parser.add_argument("--manifest", default="deployments/aevum-testnet-manifest.json")
    parser.add_argument("--min-confirmations", type=int, default=1)
    args = parser.parse_args(argv)

    # Load invoice — missing/invalid invoice JSON is INCONCLUSIVE (§11).
    try:
        invoice = load_invoice(args.invoice)
    except (OSError, json.JSONDecodeError, ValueError) as e:
        result = VerifyResult(
            status="INCONCLUSIVE",
            reason=f"invoice file unreadable or invalid: {e}",
            tx_hash=args.tx,
        )
        _emit(result)
        return result.exit_code

    # Load manifest — missing manifest is INCONCLUSIVE (cannot validate router identity).
    try:
        manifest = load_manifest(args.manifest)
    except (OSError, json.JSONDecodeError) as e:
        result = VerifyResult(
            status="INCONCLUSIVE",
            reason=f"deployment manifest unreadable: {e}",
            tx_hash=args.tx,
        )
        _emit(result)
        return result.exit_code

    rpc = RpcClient(args.rpc_url)
    verifier = Verifier(args.tx, invoice, rpc, manifest, min_confirmations=args.min_confirmations)
    result = verifier.verify()
    _emit(result)
    return result.exit_code


def _emit(result: VerifyResult):
    print(json.dumps(result.to_json(), indent=2))
    for line in result.summary_lines():
        print(line, file=sys.stderr)


if __name__ == "__main__":
    sys.exit(main())
