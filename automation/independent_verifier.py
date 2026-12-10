"""PayeeLock — automation/independent_verifier.py — read-only evidence reconciliation.
Requires NO signing wallet. Exit codes: 0 PASS, 1 FAIL, 2 INCONCLUSIVE."""
from __future__ import annotations

import json
import urllib.request

from Crypto.Hash import keccak

TUSD8 = "0x456569838f1d43009A91ebA4263147Afd7233483"
CHAIN_ID = 44005
PS_SIG = "PaymentSettled(bytes32,bytes32,address,address,address,uint256,uint256,address,uint256,bytes32)"
TR_SIG = "Transfer(address,address,uint256)"


def keccak256(data: bytes) -> str:
    h = keccak.new(digest_bits=256)
    h.update(data)
    return "0x" + h.hexdigest()


def rpc(url: str, method: str, params: list, timeout: int = 15) -> dict:
    body = json.dumps({"jsonrpc": "2.0", "method": method, "params": params, "id": 1}).encode()
    req = urllib.request.Request(url, data=body, headers={"Content-Type": "application/json", "User-Agent": "PayeeLock-verifier/1.0"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        out = json.loads(r.read())
    if "error" in out and out["error"]:
        raise RuntimeError(f"RPC error: {out['error']}")
    return out


def verify_receipt(tx_hash: str, rpc_url: str, router: str, invoice: dict,
                   expected_amount: int, expected_payout: str, expected_payer: str,
                   expected_chain: int = CHAIN_ID, expected_token: str = TUSD8) -> tuple[int, dict]:
    """Return (exit_code, report). Missing evidence -> INCONCLUSIVE (2), never PASS."""
    report: dict = {"tx_hash": tx_hash, "checks": []}
    try:
        chain = rpc(rpc_url, "eth_chainId", [])
        if int(chain["result"], 16) != expected_chain:
            return 1, {"error": f"wrong chain (expected {expected_chain})", "checks": report["checks"]}
        receipt = rpc(rpc_url, "eth_getTransactionReceipt", [tx_hash])["result"]
        if not receipt:
            return 2, {"error": "receipt unavailable", "checks": report["checks"]}
        block = rpc(rpc_url, "eth_blockNumber", [])["result"]
        confirmations = int(block, 16) - int(receipt.get("blockNumber", "0x0"), 16) + 1
        report.update(status=receipt.get("status"), block=receipt.get("blockNumber"), confirmations=confirmations)
        if int(receipt.get("status", "0x0"), 16) != 1:
            return 1, {**report, "error": "receipt status not success"}
        if confirmations < 1:
            return 2, {**report, "error": "insufficient confirmations"}
        logs = receipt.get("logs", [])
        ps_topic = keccak256(PS_SIG.encode())
        tr_topic = keccak256(TR_SIG.encode())
        ps = [l for l in logs if l.get("topics", [""])[0].lower() == ps_topic.lower()
              and (l.get("address") or "").lower() == router.lower()]
        if not ps:
            return 1, {**report, "error": "no PaymentSettled log from expected router"}
        log = ps[0]
        topics = log["topics"]
        digest = topics[1].lower()
        payee_id = topics[2].lower()
        payout = "0x" + topics[3][-40:].lower()
        data = bytes.fromhex(log["data"][2:])
        if len(data) != 224:
            return 1, {**report, "error": "malformed PaymentSettled data"}
        words = [int.from_bytes(data[i * 32:(i + 1) * 32], "big") for i in range(7)]
        payer = "0x" + f"{words[0]:040x}"
        token = "0x" + f"{words[1]:040x}"
        amount = words[2]
        checks = {
            "event_origin_router": True,
            "token_is_official_tusd8": token.lower() == expected_token.lower(),
            "amount_matches_invoice": amount == expected_amount,
            "payer_matches": payer.lower() == expected_payer.lower(),
            "payout_matches": payout.lower() == expected_payout.lower(),
            "payee_id_matches": payee_id == str(invoice.get("payeeId", "")).lower(),
        }
        # compute EIP-712 digest independently
        inv_types = [invoice[k] for k in ("payeeId", "bindingVersion", "payout", "token", "amount", "payer", "invoiceRef", "expiry", "nonce")]
        def w(x):
            s = format(x, "x") if isinstance(x, int) else str(x).lower().replace("0x", "")
            return bytes.fromhex(s.rjust(64, "0"))
        type_string = "Invoice(bytes32 payeeId,uint256 bindingVersion,address payout,address token,uint256 amount,address payer,bytes32 invoiceRef,uint256 expiry,uint256 nonce)"
        # EIP-712 struct hash = keccak256(abi.encode(typehash, static fields))
        enc = b"".join([bytes.fromhex(keccak256(type_string.encode())[2:]), *[w(x) for x in inv_types]])
        struct_hash = keccak256(enc)
        domain_enc = b"".join([
            bytes.fromhex(keccak256(b"EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)")[2:]),
            bytes.fromhex(keccak256(b"PayeeLock")[2:]),
            bytes.fromhex(keccak256(b"2")[2:]),
            int(expected_chain).to_bytes(32, "big"),
            bytes.fromhex(router[2:].rjust(64, "0")),
        ])
        computed = keccak256(bytes.fromhex("1901") + bytes.fromhex(keccak256(domain_enc)[2:]) + bytes.fromhex(struct_hash[2:]))
        checks["digest_matches"] = digest == computed.lower()
        transfers = [l for l in logs if l.get("topics", [""])[0].lower() == tr_topic.lower()
                     and (l.get("address") or "").lower() == expected_token.lower()]
        # Router custody path is TWO hops (§7 step 13, INV-C1): payer -> router -> payout.
        hops = [("0x" + l["topics"][1][-40:].lower(), "0x" + l["topics"][2][-40:].lower(),
                 int.from_bytes(bytes.fromhex(l["data"][2:]), "big")) for l in transfers]
        checks["transfer_payer_to_router"] = any(f == payer.lower() and t == router.lower() and v == expected_amount for f, t, v in hops)
        checks["transfer_router_to_payout"] = any(f == router.lower() and t == payout.lower() and v == expected_amount for f, t, v in hops)
        checks["transfer_evidence_present"] = checks["transfer_payer_to_router"] and checks["transfer_router_to_payout"]
        report["checks"] = checks
        ok = all(checks.values())
        return (0 if ok else 1), {**report, "decision": "PASS" if ok else "FAIL"}
    except Exception as e:
        return 2, {**report, "error": f"verification unavailable: {type(e).__name__}"}
