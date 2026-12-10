# PayeeLock — docs/THREAT_MODEL_FINAL.md — Final Threat Model (§4, prompt §20)

Final consolidated threat model (2026-11-23), after the source-level review
(docs/SECURITY_REVIEW_20261123.md) and the historical-signature scope decision (§9).

## Assets

1. **Settlement authority** — right to move tUSD8 from the payout address.
2. **Spending authority** — agent grants on the router.
3. **Identity binding integrity** — payeeId → payout/signer bindings (PayeeRegistry).
4. **Token custody accounting** — router's tUSD8 holdings.
5. **Verification integrity** — receipts/events consumed by the verifier.

## Threat actors

| # | Actor | Vector | Enforced by | Evidence |
| --- | --- | --- | --- | --- |
| T1 | Hostile payer/merchant — payout poisoning | Invoice payout replaced after signing | Router: `binding.payout == invoice.payout` (§7 step 8); T02, T15 | PASS |
| T2 | Hostile payer/merchant — amount tampering | Change amount after signing | Router: EIP-712 digest validation (§7 step 9); T03, X09 | PASS |
| T3 | Hostile payer/merchant — replay | Reuse settled invoice digest | Router: `_settled[digest]` (§7 step 10, INV-C4); T04 | PASS |
| T4 | Prompt-injected agent | Propose payments to wrong address | On-chain scope/version/payout/signature checks (§13 CASE D); T09 | PASS |
| T5 | Greedy agent | Over-spend | Grants: perInvoiceCap/periodCap/payeeScope/minAssurance/expiry (§8); T20a–T20j, INV-C5 | PASS |
| T6 | Impostor attester | Register/rotate bindings for fake payees | Registry: attestation (§5, §6); TR_REG tests; X12–X14 | PASS |
| T7 | Rotating signer attacker | Old invoice redirect | Router: binding.version/payout equality (§6, T12/T14) | PASS |
| T8 | Token misbehavior | Blacklist/pause/fee-on-transfer/callback | SafeERC20 + delta checks + ReentrancyGuard (§7, X01–X03, X07, X11) | PASS |
| T9 | Verifier attacker | Forged events, stale providers, corrupted RPC | Verifier: receipt/event validation, exit codes 0/1/2; T17–T18, X10, X18, X19 | PASS |
| T10 | Signature attacker | High-s, zero/recovered-address | Router `_recoverSigner` (high-s + v-normalization) (§10 T10); X08–X09 | PASS |
| T11 | Registry-mutation attacker | Unauthorized binds/revokes/rotates | Registry: attester model, auditable events (§5, X13, TR_REG) | PASS |
| T12 | Hostile attester vs. revoked binding | Stale attester uses revoked status | TR_REG_05 (register blocked), TR_REG_12 | PASS |
| T13 | Attester confusion | Payee thinks attester = legal identity | Documented: L0/L1 ≠ legal identity (§5; TR docs) | PASS |

## Verifier trust model

Independent of router state: re-derives digest, matches Transfer evidence,
validates settlement commitment, reports exit codes 0/1/2. Never trusts tx inclusion
(§10; verifier README; T16–T18).

## Honest residual risks (docs/RESIDUAL_RISKS.md)

1. Honest-but-malicious merchant within limits — by design (§8, §20).
2. Hostile-but-authorized attester can register payees — registry-integrity risk.
3. Approximate period caps (§8, §25, KNOWN_LIMITATIONS.md).
4. Historical signature validity → INCONCLUSIVE (§9).
5. Donations inert but present (§10, X14, T19).
6. Demo single-wallet simplification (§12).
7. Not a formal security audit (prompt honesty: "Do not claim audited or production-grade security").

## Verdict

THREAT_MODEL_FINAL: **PASS (moderate residual risk, documented)**. No high/critical
issues found in the source-level review. Production audit: NOT CLAIMED.

## Key invariants recap

- INV-C1, C2, C3, C4, C5 — PASS (PayeeLockInvariants, docs/TEST_MATRIX.md).
- Router custody accounting: router balance net-zero during settlement (§7 step 14).
- Donations to router inert (no withdrawal path — no router-withdraw functions exist, §7, X14).
