# PayeeLock — docs/ARCHITECTURE.md — System Architecture (Aevum Builder Challenge #1 §20)

## Overview

PayeeLock: an invoice can settle only to the payout address cryptographically
bound to the attested payee and explicitly signed into that invoice — enforced
at on-chain settlement time, not merely displayed in a wallet warning.

Core interaction (§4):

```
Attester -> PayeeRegistry            (appends payee identity bindings)
Payee    -> signed invoice            (EIP-712, bound to payeeId+version+payout, §7/§9)
Payer    -> PaymentRouter             (direct: payInvoice)
Agent    -> PaymentRouter             (authorized: payFor)
PaymentRouter -> tUSD8.transferFrom   (SafeERC20, checks-effects-interactions)
Blockchain -> PaymentSettled event    (descriptive settlement event, §10)
Verifier -> independent receipt evaluation (verifier/verify_payment.py)
```

## Contracts

### `PayeeRegistry.sol` (src/PayeeRegistry.sol)

Payee identity bindings (§5); **activated** versions are append-only — a scheduled-but-not-yet-activated rotation reuses the `activeVersion+1` slot and can be overwritten in place before activation (see docs/KNOWN_LIMITATIONS.md). Each payee has: `payeeId`, `bindingVersion`,
`payout` address, `signer` (invoice signer), `attester`, `nameCommitment`, `assuranceLevel`,
`evidenceRef`, `validFrom`, `validUntil`, `supersededAt`, plus `rotationCancelled` metadata.

- `registerPayee(...)` — attester (msg.sender) appends an initial active binding. Requires explicit attester authorization (§5, §6); attester changes are audited via events.
- `scheduleRotation(...)` / `activateRotation(...)` — rotation + actual 24h timelock (§6). Activation requires `block.timestamp >= scheduledAt + TIMELOCK_SECS` (86400 production; constructor param). Old invoices become invalid after activation (the router validates bindingVersion == active version).
- `cancelScheduledRotation(...)` — authorized cancellation (requires active binding attester still authorized).
- `activateRotation(...)` is permissionless after the timelock, but only while the attester that scheduled the rotation is still authorized.
- `authorizeAttester(...)` / `revokeAttester(...)` — auditable attester permission changes (§5). Caller must be an authorized attester. The deployer is bootstrapped as the initial attester in the constructor (`PayeeRegistry(uint256 timelockSecs)`, signature unchanged); the last attester cannot be revoked; `attesterCount()` is public.
- `getActiveBinding(payeeId)` / `getBinding(payeeId, version)` — current-state binding access.
- Storage: `_versions[payeeId][version]` map + `activeBinding` copy — append-only for **activated** versions; the pending (scheduled, not-yet-activated) slot at `activeVersion+1` can be overwritten in place by an authorized attester before activation (see docs/KNOWN_LIMITATIONS.md). No private identity documents stored on-chain.

### `PaymentRouter.sol` (src/PaymentRouter.sol)

Settlement enforcement (§7). One supported token: the official tUSD8 at construction (§7, §16).

Validation order (§7 steps 1–16):

1. Validate Aevum chain/domain (`chainId` immutable).
2. Validate token address (exactly one supported token).
3. Validate invoice amount > 0.
4. Validate invoice expiry.
5. Validate authenticated payer (`payInvoice`: msg.sender; `payFor`: owner).
6. Validate active payee binding.
7. Validate binding version (`bindingVersion == invoice.bindingVersion`).
8. Validate payout equality (`binding.payout == invoice.payout` — old invoices never redirect, §6).
9. Validate payee invoice signature (EIP-712, §9).
10. Validate nonce / invoice digest unused (`_settled[digest]` — INV-C4).
11. Validate delegated-agent authority if applicable (§8).
12. Set the invoice as consumed atomically.
13. Transfer exactly the intended amount (SafeERC20, checks-effects-interactions; balance-delta checks, §7 step 14).
14. Meaningful token balance deltas (net zero, INV-C1).
15. Emit `PaymentSettled` with sufficient evidence (§10).
16. Record settlement commitment.

Agent model (§8):

- `grantAgent(agent, perInvoiceCap, periodCap, periodSeconds, expiry, payeeScope, minAssurance)` — owner grants restricted authority (agent holds no funds).
- `payFor(owner, invoice, signature)` — enforces: active owner-issued grant, correct msg.sender, authorized owner as funding source, correct invoice payer field, per-invoice maximum, period spending cap, payee scope, minimum assurance, grant expiry, explicit revocation, replay prevention, owner allowance constraints.
- `revokeAgentGrant(agent)`.

Reentrancy: `nonReentrant()` on all state-changing entry points (X07 test).

Invariants (§14):
- **INV-C1**: Router call does not change router's tUSD8 balance during a valid settlement (net-zero).
- **INV-C2**: Donations to the router remain inert and cannot be withdrawn through router operations (X14, T19).
- **INV-C3**: A completed payment transfers the exact value required by the invoice (INV-C3, T01).
- **INV-C4**: An invoice digest can settle at most once (T04).
- **INV-C5**: Agent spending stays within configured period limits (INV-C5, T20e).

### `Canary.sol` (src/Canary.sol)

Read-only on-chain feasibility canary (§15, §16): `PayeeLockCanary` deployed on Aevum Testnet as a disposable probe; calls into deployed contracts via eth_call (no side effects).

## Web app (§12)

React + Vite (`web/`): 4 screens —
1. Payee Registration (§5) — wallet connect, authorize + register demonstration payee.
2. Invoice Builder (§7, §9) — build + EIP-712 sign a 2.50 tUSD8 invoice (bound to payeeId + bindingVersion + payout), export JSON.
3. Payment Console (§8, §12) — payer approves tUSD8, executes `payInvoice`; agent section executes `payFor`.
4. Payment Receipt (§11, §10) — verify actual receipt from the chain (emitting router, event args, settlement commitment, Transfer evidence), export evidence JSON.

All screens AEVUM TESTNET ONLY (chainId 44005); the network banner is explicit. Mobile-responsive, keyboard accessible, no dead buttons, no fake balances (receipt screen shows only real chain data).

## Agent demo (§13)

Deterministic agent + 5 cases (A–E) against the local mock chain; deterministic fixtures. Live LLM: NOT VERIFIED.

## Verifier (§11)

Independent Python CLI `verifier/verify-payment --tx <hash> --invoice <file>`.

## Documents (§20)

All in `docs/`: ARCHITECTURE, THREAT_MODEL, TRUST_ASSUMPTIONS, PAYMENT_PROTOCOL,
DESIGN_DECISIONS, DEPLOYMENT, TEST_MATRIX, KNOWN_LIMITATIONS, DEMO_SCRIPT, JUDGING_SCORECARD,
ORGANIZER_INQUIRY.
