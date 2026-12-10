# PayeeLock — automation/SCENARIO_MATRIX.md — Deterministic Scenario Runner

## LOCAL mode (Anvil, MockTUSDToken — not Aevum)

| ID | Scenario | Expected | Evidence |
| --- | --- | --- | --- |
| A | Successful payee-signed 2.50 tUSD8 settlement (payer; payee signer; deployer = attester) | PASS — exactly 1 new successful tx; payout +amount, payer −amount, router 0; `isSettled` true | evidence/runs/<id> |
| B | Wrong recipient (payout replaced by look-alike) | REJECT at proposal stage, failed check `binding.payout == invoice.payout`; no state change | same |
| C | Amount tampered after signing | FAIL at submit, router revert **`InvalidSignature`**; no state change | same |
| D | Prompt-injected unregistered payee | REJECT at proposal stage, registry revert `PayeeNotRegistered`; no state change | same |
| E | Replay of the settled invoice A | FAIL at submit, router revert **`InvoiceAlreadySettled`**; no state change | same |

Rows A–E are what `automation/runner.py` actually executes (`SCENARIOS`). A negative case passes
only when it is rejected for the listed reason: a rejection for any other reason (for example
`ExpiredInvoice` from a stale fixture) FAILS the run. Invoices are signed/derived at run time, so the
result does not depend on the date. Revoked agent grant and old-version invoice after rotation are
covered by the Foundry suite (T20b, TR_REG/T-rotation tests), not by this runner.
| F | Wrong chain/domain (off-chain/local test) | InvalidSignature (Foundry T05) | Foundry suite |
| G | Receipt tampering (token/recipient/digest/tx ref) | FAIL / exit 1 | verifier tests + harness verify |
| H | Evidence unavailable (missing receipt/RPC) | INCONCLUSIVE / exit 2 | verifier tests + harness verify |

## TESTNET mode (Aevum, official tUSD8 — only with approved manifest)

- GATE 4 approval required. No broadcast without it.
- Scenario A (small genuine settlement) + B/C/D (negative cases) broadcast **only if explicitly listed** in the approved manifest; otherwise local/read-only simulation.
- Each scenario records: tx hash, receipt status, block, confirmations, events, balance deltas, verifier exit code, journal status.

## Conservation checks (per successful settlement)

- payout balance delta == invoice amount (6-decimal units).
- payer delta == amount (plus documented fees, if any — verify actual token behavior).
- router balance net-zero during settlement (INV-C1); donations inert (INV-C2).
- digest settles at most once (INV-C4); revoked authority cannot settle.
- aggregate successful transfers ≤ manifest cap; no uncontrolled approvals after lifecycle.

## Notes

- No scenario claims testnet PASS from Anvil evidence.
- Intentionally reverting testnet transactions require explicit manifest inclusion.
- Restart/resume uses the durable journal (automation/RECOVERY_POLICY.md).
