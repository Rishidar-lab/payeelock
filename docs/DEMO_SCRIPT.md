# PayeeLock — docs/DEMO_SCRIPT.md — Live Demo Script (Aevum Builder Challenge #1, §21)

> Three-to-five-minute live demo of the Aevum Testnet settlement flow.
> Requires: Aevum Testnet deployment (§16, approval-gated), funded test wallets.

## Slides (timing, §21)

| Time | Section |
| ---- | ------- |
| 0:00 | Introduce the business problem (poisoning redirects invoices) |
| 0:30 | Registration of the legitimate payee |
| 1:10 | Generate + sign a 2.50 tUSD8 invoice |
| 1:45 | Payment succeeds on Aevum Testnet |
| 2:15 | Poisoned-address attempt rejected |
| 2:50 | Agent payment permission boundaries |
| 3:25 | Replay/unauthorized payment rejected |
| 4:00 | Independently verify the successful receipt |
| 4:35 | Attester trust, limitations, reuse |

## Technical demo steps (local equivalent: `agent/run-local-demo.sh`)

### 0:00 — Problem
- "Payment poisoning: someone intercepts a memo and changes the payout address;
  stablecoin lands in the wrong place." (docs/PAYMENT_PROTOCOL.md — Invoice/T02.)

### 0:30 — Registration
- Web app (Screen 1: Payee Registration): connect testnet wallet → authorize +
  register the demonstration payee (L0, §5).
- `web/src/screens/PayeeRegistrationScreen.tsx` — registry calls.

### 1:10 — Invoice signing
- Web app (Screen 2: Invoice Builder): build + EIP-712 sign a 2.50 tUSD8 invoice
  (bound to payeeId + version + payout, §9). Export JSON.
- `agent/agent.mjs` CASE A fixture: `agent/fixtures/invoice-A.json`.

### 1:45 — Payment succeeds
- Payment Console: approve + `payInvoice` → read chain status.
- Real: on Aevum Testnet (approval-gated, §24). Evidence: tx hash + explorer link
  (§16, §10).

### 2:15 — Poisoned address attempt
- Show PayeeLock rejects payout-mismatch invoices: T02 (`PaymentRouterTests`).

### 2:50 — Agent boundaries
- grantAgent + payFor (§8); show grant limits enforced (T20a–T20j).
- `agent/agent.mjs --case A` on local chain (evidence: `evidence/AGENT_DEMO_CASE_A.txt`).

### 3:25 — Replay/unauthorized rejected
- T04 (replay), T09 (prompt-injected payee), T12/T14 (rotated signer), T20e (period).

### 4:00 — Independent verification
- `verifier/verify_payment.py --tx <hash> --invoice <file>` → PASS (§11).

### 4:35 — Attester trust, limitations, reuse
- Cite docs/THREAT_MODEL.md, docs/KNOWN_LIMITATIONS.md, docs/TRUST_ASSUMPTIONS.md.
- Not quantum-resistant; no archival EIP-1271 (§9); no audit; reuse: same binding
  rotates via scheduleRotation + 24h timelock (§6).

## Notes

- Every on-chain claim needs real tx hashes (§13). Local evidence: `evidence/`.
- Testnet settlement: `scripts/deploy.sh` + `scripts/smoke-local.sh` +
  `agent/run-local-demo.sh` (LOCAL TEST ONLY — not Aevum Testnet).
- Finalist live presentation must follow organizer rules (§21).
- A recording does not replace the mandatory live finalist presentation (§21).
