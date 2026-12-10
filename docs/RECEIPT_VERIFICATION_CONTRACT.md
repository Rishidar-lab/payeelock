# PayeeLock — docs/RECEIPT_VERIFICATION_CONTRACT.md — Receipt Verification Contract (§7)

Contractual definitions of the verifier's behavior (prompt §7, §11), after the "COMPLETE AND VERIFY" audit (2026-11-23).

## Exit codes (§11 — contractual)

| Code | Meaning | When |
| --- | --- | --- |
| 0 | PASS | All checks passed |
| 1 | FAIL | Evidence positively contradicts the claim or is malformed/mismatched |
| 2 | INCONCLUSIVE | Evidence unavailable/incomplete/ambiguous; **never prints PASS** |

Exit codes 0/1/2 are contractual; verifier tests `verifier/test_verify_payment.py` (35 tests, all passing; evidence/VERIFIER_RESULTS.txt).

## PASS (exit 0) — every check must pass

1. `eth_chainId` == manifest chainId (44005).
2. Receipt exists (`eth_getTransactionReceipt` → non-null).
3. Receipt `status == 1`.
4. `PaymentSettled` logs emitted by the expected router (`log.address == manifest.router`) — "no look-alike event from another address".
5. Router implementation present (`eth_getCode` non-empty).
6. Confirmations ≥ `--min-confirmations` (default 1).
7. Invoice digest recomputed (EIP-712) == event digest — cross-checked with `router.digestInvoice` via `eth_call`.
8. `event.payeeId == invoice.payeeId`; `event.payout == invoice.payout`; `event.payer == invoice.payer`; `event.token == invoice.token`.
9. `event.bindingVersion == invoice.bindingVersion`; `event.amount == invoice.amount`.
10. `event.settlementCommitment == keccak256(abi.encode(digest, payeeId, bindingVersion, payout, token, amount, payer))` AND `router.settlementCommitment(digest)` (eth_call) == event commitment.
11. `token == invoice.token == manifest tUSD8`.
12. Token decimals == manifest (6).
13. Official tUSD8 `Transfer(payer → payout, value == amount)` log present in receipt.
14. `router.isSettled(digest) == true`.

## FAIL (exit 1) — when the evidence contradicts

- Receipt missing (receipt is null on existing RPC) — `test_receipt_missing`.
- Transaction status ≠ success.
- Wrong router (event not from manifest router) — `test_wrong_router`.
- Wrong token — `test_wrong_token`, `test_commitment_mismatch_on_chain`.
- Wrong payer — `test_wrong_payer`.
- Wrong recipient — `test_wrong_recipient`.
- Wrong amount — `test_wrong_amount`.
- Forged event (no matching Transfer) — `test_forged_event_no_transfer`.
- Wrong invoice digest — `test_wrong_invoice_digest` (tampered invoice).
- Missing code / implementation mismatch — `test_missing_code`.
- Incorrect token decimals — `test_incorrect_token_decimals`.
- Stale or wrong chain provider — `test_wrong_chain_provider`.
- Insufficient confirmations (0 < 1) — exit 2, see below.
- Malformed input — `test_malformed_invoice_json`, `test_missing_invoice_json`, `test_invoice_missing_fields`, `test_missing_manifest`.
- Router digest mismatch (manual != router) — `test_digest_mismatch`-class checks.
- Historical signature validity not provable without archive RPC — **separate claim → INCONCLUSIVE (§9)**, not FAIL.

## INCONCLUSIVE (exit 2) — never print PASS

- RPC failure (transport, timeout, malformed JSON response, RPC error field) — `test_rpc_failure`, `test_rpc_response_corruption`.
- Insufficient confirmations (`confirmations < min-confirmations`, incl. 0 with tx at chain tip) — `test_insufficient_confirmations`, `test_missing_block_data` (receipt without blockNumber).
- Invoice JSON missing/unreadable/malformed/missing required fields.
- Manifest missing/unreadable.
- Missing block data (receipt without blockNumber).

## API contract

- CLI: `verify-payment --tx <hash> --invoice <file> [--rpc-url <url>] [--manifest <file>] [--min-confirmations <n>]` (shim: `verifier/verify-payment`).
- JSON output on stdout: `{status, exitCode, reason, txHash, receipt, event, transfer, rpc, confirmations, checks[]}`.
- Human-readable summary on stderr.
- `INCONCLUSIVE` never prints `PASS` (§11).
- `--min-confirmations` default 1.

## Regressions (COMPLETE-AND-VERIFY pass: 23 unit tests; suite since grown to 35 — see docs/TEST_MATRIX.md)

New in "COMPLETE AND VERIFY" pass: `test_wrong_payer`, `test_wrong_recipient`,
`test_commitment_mismatch_on_chain`, `test_malformed_invoice_json`,
`test_missing_block_data`. All 5 new tests + 18 existing = 23 (evidence/VERIFIER_RESULTS.txt).

## Notes on ambiguous cases (honest scope, prompt §7/§11)

- "Missing receipt": we define FAIL (receipt null on an existing RPC = tx not found/mined).
- RPC errors: INCONCLUSIVE (§11: distinguish network/RPC uncertainty).
- Contract upgrade after settlement: the verifier reads current state; historical
  claims about the original router implementation are INCONCLUSIVE (§9).
- Fresh passes always verified empirically (each exit code has a unit test).
