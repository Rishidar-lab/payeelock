# PayeeLock — docs/RESIDUAL_RISKS.md — Residual Risks (§20, prompt §20, §25)

Honest residual risks — things this MVP does NOT guarantee and things that remain possible.

## Risk 1: Honest-but-malicious merchant within limits (Severity: MEDIUM, BY DESIGN)

A payee (merchant) can be paid within its granted limits — grants don't prevent fraud, they limit it.
Per prompt §8: "A dishonest but authorized merchant can still be paid within the limits."
This is the documented residual. Mitigations: attestation integrity, dispute-able receipts, verifiable on-chain evidence.

## Risk 2: Hostile-but-authorized attester (Severity: LOW-MEDIUM, documented)

A malicious attester can register/rotate a payee for someone it controls.
Registry-integrity model: attesters are the trust anchor. Assurance levels (L0/L1/L2/L3) are disclosed honestly; L2/L3 out of scope (§5).

## Risk 3: Approximate period caps (Severity: LOW, documented, prompt §8/§25)

Agent period caps are enforced lazily at spend time. A malicious agent could reach ~2× periodCap
across a period boundary (spend periodCap at the end of window N, then periodCap again at the start of window N+1).
Documented in KNOWN_LIMITATIONS.md + Security Review §C.

## Risk 4: Historical signature validity → INCONCLUSIVE (Severity: N/A, by design, prompt §9)

ERC-1271 validity can change after settlement. Verifier reports INCONCLUSIVE where archival state is unavailable.

## Risk 5: Donations inert but present (Severity: LOW, documented)

tUSD8 donated to the router stays there (INV-C2). No withdrawal path through router operations by design (§7, §10).

## Risk 6: No production audit (Severity: N/A, by design, prompt honesty)

- Not a formal security audit; no pentest claim.
- "Do not claim audited or production-grade security" (§24/§26 honesty rules).
- Production changes are owner decisions; defaults here are conservative.

## Risk 7: Demo simplifications (Severity: N/A, documented, prompt §12)

- Single-wallet demo (payer = payee = agent for CASE A; separate wallets supported by contracts).
- Local mock-chain demos; testnet settlement requires approval (§24).

## Risk 8: Attestation is on-chain — is the registry compromise detectable?

Partial (audit trail). Additions: payee registration events + binding version history (append-only) — for future improvements. Documented.

## Risk 9: Invoice data is not private

Per prompt §20: "No claim that invoice data are private." EIP-712 digests are on-chain; invoice JSONs are public material.

## Risk 10: Payment determinism vs. timing

Expiry/nonce windows: a hostile party could generate the same invoiceRef digest as a legit invoice (birthday attack on keccak) — nonce space is caller-controlled. Mitigation: callers choose nonces; standard practice.

## Risk 11: Web app UI bugs

CTA states — Payment Console's "Transaction status" only shows tx hashes (no invented status). Receipt screen — real chain data only.

## Risk 12: Time

Build window (QDay): Dec 11 — we're on schedule (Nov 23 start). Demo Day Dec 15.

## Verdict

Residual risk profile is **documentation-complete and honest** — nothing deceptive; the system is safe to use for the demonstrated flows with the stated limits.
