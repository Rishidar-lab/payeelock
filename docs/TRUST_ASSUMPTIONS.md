# PayeeLock — docs/TRUST_ASSUMPTIONS.md — Trust Assumptions (Aevum Builder Challenge #1)

## Primary trust anchor: PayeeRegistry (§5, §6)

The **PayeeRegistry** is the single source of truth for payee bindings. Everything
the router trusts is enforced against the registry at settlement time:

- `binding.active` — the binding is active at settlement.
- `binding.validUntil > now` — the binding is not expired.
- `binding.version == invoice.bindingVersion` — the invoice names the exact active version.
- `binding.payout == invoice.payout` — the invoice names the exact payout address.
- `binding.signer == ecrecover(digest)` — the payee signed this invoice.

## Secondary trust: PayeeRegistry attesters (§5)

Attesters assert new bindings and rotations (`registerPayee`, `scheduleRotation`).
Attestation is **explicit, auditable, and revocable**:

- `authorizeAttester` / `revokeAttester` — permission changes are events (§5, §6). Both require the
  CALLER to be an authorized attester. The registry **deployer is the initial attester** (constructor
  bootstrap); every other attester must be authorized by an existing one. (Until 2026-11-30
  `authorizeAttester` had no caller check and any account could authorize itself — fixed; regression
  tests `TR_REG_13`–`TR_REG_17`.)
- The last authorized attester cannot be revoked (`LastAttester`), so the registry cannot be left
  without anyone able to manage it.
- A revoked attester cannot register/schedule/cancel (X04–X12 adversarial tests), and a rotation it
  scheduled before being revoked cannot be activated.
- **The attester set is flat (no owner, no per-payee ownership, no quorum).** Any single authorized
  attester can authorize or revoke any other attester, register any unused `payeeId`, and schedule,
  overwrite or cancel a rotation for ANY payee — including payees registered by another attester.
  One compromised attester key is therefore sufficient to redirect a payee after the timelock. The
  timelock and the events give time and visibility to react; they do not prevent it.

### What attestation is NOT (§5 — honesty)

- **Not legal identity.** L0 is self-asserted/key-control demonstration; L1 "Domain
  control, only if actually verified" is enumerated but L1 is NOT implemented as a
  legally verified business identity; L2/L3 (Regulated KYB) are outside this MVP.
- **Not guaranteed fraud prevention.** A rogue attester can register a payee for
  someone they control (within registry rules) — that is the attester's trust.
- **Not private.** "Business names must not be represented as private merely because
  they are hashed" — name commitments (`nameCommitment`) are salted hashes; the
  **activated** binding data is on-chain append-only (a pending, not-yet-activated rotation slot
  can be overwritten in place before activation — see docs/KNOWN_LIMITATIONS.md).

## Agent trust (§8)

- Agent grants are enforced on-chain: `grantAgent` + `payFor`. The agent holds no
  owner funds; the owner is the funding source (§8).
- Prompt injection cannot change spending authority — all limits are on-chain
  (perInvoiceCap, periodCap, payeeScope, minAssurance, expiry, revocation, replay).
- Residual risk (honest merchant within limits) documented in THREAT_MODEL.md.

## Token trust (§7)

- Exactly one supported token (official tUSD8 at construction).
- SafeERC20 + nonReentrancy + balance-delta checks; donation to the router is inert (§10, X14/T19).
- Unexpected token behavior (paused, blacklisted, fee-on-transfer, callbacks) → clean reverts (§7 adversarial tests).

## Verifier trust (§11)

The verifier is **independent of the router's own views** where practical:
- It re-derives the EIP-712 digest (and cross-checks `router.digestInvoice`).
- It matches the official tUSD8 `Transfer(payer → payout, amount)` in the receipt.
- It checks settlement commitments and the `PaymentSettled` event arguments.
- It reports PASS / FAIL / INCONCLUSIVE; INCONCLUSIVE never prints PASS.

Independent signature validity is **INCONCLUSIVE** per prompt §9 (no archival state).

## Minter trust

tUSD8 on Aevum Testnet is a testnet token (verified on-chain: symbol "tUSD8",
decimals 6, ~3.23M supply). Mainnet tUSD8 is NOT used (§16, §20: no mainnet readiness).

## Honest limitations (§20)

No production audit; no quantum-resistant signatures; no multi-chain settlement;
approximate period caps; invoices are not private data; no legal KYC. All documented.
