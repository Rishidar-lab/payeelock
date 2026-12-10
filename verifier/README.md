# PayeeLock — Independent receipt verifier (Aevum Builder Challenge #1 §11)

Independent Python receipt verifier. Re-derives the EIP-712 invoice digest
(prompt §9), validates the `PaymentSettled` event arguments (§10), matches the
official tUSD8 `Transfer` evidence, and records the settlement commitment.

## CLI (§11)

```sh
verify-payment --tx <tx-hash> --invoice <invoice.json> \
    [--rpc-url <url>] [--manifest <file>] [--min-confirmations <n>]
```

- `--rpc-url`: default `https://rpc-test.qday.info`.
- `--manifest`: default `deployments/aevum-testnet-manifest.json` (router + official tUSD8 address).
- `--min-confirmations`: default 1.

## Exit codes (§11)

| Code | Meaning |
| ---- | ------- |
| 0    | PASS |
| 1    | FAIL |
| 2    | INCONCLUSIVE (never prints PASS) |

Output: JSON result on stdout; readable terminal summary on stderr.

## Exit-code semantics (documented decisions)

- **Missing receipt** (receipt is null on an existing RPC): FAIL (exit 1) — the tx is not mined/exists.
- **Missing/invalid invoice JSON or manifest**: INCONCLUSIVE (exit 2).
- **RPC errors / transport failures / corrupted RPC responses**: INCONCLUSIVE (exit 2).
- **Insufficient confirmations**: INCONCLUSIVE (exit 2).
- **Stale or wrong chain provider**: FAIL (exit 1) — chainId mismatch.

## Invoice JSON (prompt §7)

```json
{
  "payeeId": "0xcccc...",
  "bindingVersion": 1,
  "payout": "0xbbbb...",
  "token": "0x456569838f1d43009A91ebA4263147Afd7233483",
  "amount": 2500000,
  "payer": "0xaaaa...",
  "invoiceRef": "0xdddd...",
  "expiry": 1764012345,
  "nonce": 1001
}
```

## Validation performed (§11)

1. Chain ID (`eth_chainId`) matches the manifest.
2. Receipt exists (`eth_getTransactionReceipt`), status success.
3. `PaymentSettled` emitted by the expected router (no look-alike event addresses).
4. Router implementation present (`eth_getCode` non-empty).
5. Confirmations ≥ `--min-confirmations`.
6. Event digest == recomputed EIP-712 digest (`router.digestInvoice` cross-check).
7. `payeeId`, `payout`, `payer`, `token`, `bindingVersion`, `amount` match the invoice.
8. `settlementCommitment` matches the recomputed formula (and router storage).
9. Token decimals match (6 for tUSD8).
10. Official tUSD8 `Transfer` evidence in the receipt: the router takes custody and pays out in the
    same transaction, so BOTH hops must be present for the exact amount — `Transfer(payer → router)`
    and `Transfer(router → payout)`. Logs are decoded as standard ERC-20 (`from`/`to` indexed topics,
    one data word). A lone direct `payer → payout` Transfer is not accepted as router settlement.
11. `router.isSettled(digest) == true`.

Malformed or undecodable evidence never crashes the CLI and never yields PASS: an unexpected
receipt/log shape is reported as INCONCLUSIVE (exit 2).

## Relationship to `automation/independent_verifier.py`

`verify_payment.py` (this CLI) is the documented, unit-tested verifier. The E2E harness
(`automation/runner.py`) additionally runs the smaller `automation/independent_verifier.py`
implementation and requires BOTH to pass on the real receipt of every local run
(`independent_receipt.json` and `verifier_cli_receipt.json` in the run directory).

## Fixed 2026-11-30 (was broken on real receipts)

Until 2026-11-30 this CLI could not verify any real settlement, and the offline tests did not
notice because their hand-built fake receipt shared the same wrong assumptions:

- the Transfer decoder expected three data words (real ERC-20 logs carry one) and raised;
- Transfer evidence was matched as a single `payer → payout` hop (the router path is two hops);
- the EIP-712 digest ABI-encoded the `0x1901` prefix as a 32-byte word instead of two bytes, so the
  recomputed digest never equalled the router's.

The tests now build real-shaped logs and replay `fixtures/anvil_settlement_receipt.json`, a
recording of real node responses for a real local settlement (LOCAL Anvil, chain 31337,
MockTUSDToken — not Aevum Testnet evidence).

## Unit tests (offline: FakeRpc + recorded real receipt)

```sh
python3 -m unittest discover -s verifier -v      # 35 tests
```

Re-record the real-receipt fixture from a running local chain (read-only, no key):

```sh
python3 verifier/record_fixture.py --tx <hash> --invoice <invoice.json> --manifest <manifest.json> \
    --rpc-url http://127.0.0.1:8545 --out verifier/fixtures/anvil_settlement_receipt.json
```

Required §11 test cases covered:
missing receipt, RPC failure, wrong router, wrong token, wrong amount, forged
event, wrong invoice digest, insufficient confirmations, missing invoice JSON,
missing code / implementation mismatch, RPC response corruption, stale/wrong
chain provider, incorrect token decimals.
