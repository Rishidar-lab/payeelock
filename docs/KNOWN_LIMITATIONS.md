# PayeeLock — docs/KNOWN_LIMITATIONS.md — Known Limitations (§20, prompt §20, §25)

Honest limitations. Not part of the MVP's defense — acknowledged scope.

## Protocol

- **No real KYC/KYB.** Assurance levels are stored on-chain; L0/L1/L2/L3 are
  attestation levels, not legal identity (§5). "Business names must not be
  represented as private merely because they are hashed" — commitments only.
- **No guaranteed fraud prevention.** A hostile-but-authorized merchant can be
  paid within limits; a dishonest attester can register a payee for someone they
  control (within registry rules). (Prompt §8, §20.)
- **Approximate period caps** (§8, §25): agent period caps are enforced lazily at
  spend time; a malicious agent could reach ~2× `periodCap` across a period
  boundary (spend `periodCap` near the end of window N and again at the start of
  window N+1). No ezakt analysis; the approximation is documented.
- **No quantum-resistant signatures.** Native PQ signature precompiles are not
  required (§2). EOA signatures (P0) only (§9).
- **No archival EIP-1271 proofs.** EIP-1271 validity may change after settlement;
  the verifier reports INCONCLUSIVE (§9).
- **No mainnet readiness / multi-chain settlement.** Aevum Testnet only (§20).
- **No production audit.** All limits are per-prompt defaults; production changes
  are owner decisions.
- **Invoices are not private data** (§20).
- **Demo uses one wallet for payer/payee/agent** (§12) — single-wallet simplicity.
- **Not a wallet warning: enforced at settlement** — the core guarantee is real,
  but it depends on the registry's attestation integrity.

## Trust model

- Router trusts the PayeeRegistry at settlement time (active binding, version,
  payout, signature, expiry, scope, caps).
- Agent grants are on-chain and cannot be bypassed by LLM prompts (§8).
- Token trust: official tUSD8 only; donations are inert by design (INV-C2).

## Testing limits

- Gas figures: local anvil + local mock chain; not representative of Aevum Testnet
  gas (different EVM implementation).
- Confirmations: verifier reports `receipt.blockNumber`-based confirmations;
  "sufficient" = `--min-confirmations` (default 1). No finality beyond the chain.

## Residual risks (documented, not denied)

- Attester compromise: a malicious attester can register/rotate a payee for
  someone they control (within registry rules). Mitigation: registry event
  auditability; L0 for SMEs.
- Flat attester set (not fixed in this version): attester authorization is restricted to
  already-authorized attesters (deployer = initial attester), but there is no owner, quorum or
  per-payee ownership. Any ONE authorized attester can revoke the others (all but the last),
  authorize new ones, and schedule/overwrite/cancel a rotation for any payee. Scheduling again
  while a rotation is pending overwrites that pending version in place (the pending slot is not
  append-only). `cancelScheduledRotation` is refused while the ACTIVE binding's attester is
  revoked (a second cancel also reverts, `RotationAlreadyCancelled`); even then the pending
  rotation can still be stopped WITHOUT cancelling it: any
  authorized attester can overwrite the pending slot (while the active binding is unexpired), or
  re-authorize the active binding's attester and then cancel. Revoking the attester that scheduled
  the rotation blocks its ACTIVATION only for as long as that attester stays revoked; it is not the
  only remedy (independent-review correction, 2026-12-05). Deploying the registry through a factory contract would make the factory the sole
  attester (unmanageable registry) — deploy from an EOA.
- Paymentprocessor-level fraud: the router prevents address-poisoning attacks,
  not all fraud (e.g., paying an intentionally rogue payee for their own payment).

## Explicitly not implemented

- EIP-1271 historical signature validity (archival).
- ERC-4337, Permit2, x402 facilitator, native PQ precompiles.
- Multi-chain settlement, gasless payments.
- Production KYC/KYB.
- Audit (production).
- Admin sweep functions (§7: "Do not introduce an admin sweep function").

## Independent-review clarifications (Lucy / Codex gpt-6.2-sol, 2026-12-10)

- **ERC-8004 confirmation is an additive, off-chain pre-payment check — NOT an on-chain settlement gate.** `PaymentRouter` never calls `PayeeIdentityBinder.confirmPayee`. A caller may query `confirmPayee()` before paying, but the on-chain Confirmation-of-Payee lock is the signed `PayeeRegistry` binding (payout bound to `payeeId`, EIP-712 signed, checked at settle). A registered payee with a valid binding can be paid even when ERC-8004 confirmation is false or absent.
- **The 2.50 tUSD8 aggregate is an off-chain demo budget, not an on-chain invariant.** The on-chain per-grant/per-window cap (`grantAgent`/`_checkGrantPreTransfer`/`_spendPeriod`) can allow up to ~2x the per-window cap across two adjacent windows, and direct `payInvoice` payments are outside agent-grant accounting. The "exactly one 2.50 tUSD8" demo ceiling is enforced off-chain (BudgetLedger / manifest guard / owner); the manual signing path enforces only the single declared transfer amount, with no aggregate ceiling.
- **`validFrom` is stored but not enforced at settlement.** A binding with a future `validFrom` is active immediately (the active-binding / settle checks test `validUntil`/expiry, not `validFrom >= block.timestamp`). Mitigated: bindings are attester-only. Latent for production; zero impact on the single-settlement local demo.
