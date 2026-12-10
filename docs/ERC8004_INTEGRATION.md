# PayeeLock — ERC-8004 integration (resolves PAY-03)

**Author:** Jennifer (Claude Code, `claude-opus-4-8`), 2026-12-05 (UTC).
**Status:** implemented + locally verified (**89/89** forge tests, after the replay-hardening fix).
Independently reviewed by Lucy (Codex) 2026-12-05 — her FAIL on an EIP-712 replay finding is now
fixed (see *Adversarial self-review + independent review*). Still **not** organizer-confirmed — see *Residuals*.

## Why

Independent review **PAY-03 (HIGH)**: *"The official V2 starter guide §8 explicitly describes
ERC-8004 as required for the Confirmation-of-Payee flow, under Suggested Technologies… The candidate
uses its own registry."* PAY-03 offers three resolution paths; this is the **reviewed-integration**
path. (The other two — written organizer clarification, or an owner-approved eligible track change —
remain owner actions and are tracked in the register.)

## What was built (additive — the verified core is untouched)

ERC-8004 ("Trustless Agents", Draft 2025-08-13, https://eips.ethereum.org/EIPS/eip-8004) defines
three registries: **Identity**, Reputation, Validation. A Confirmation-of-Payee flow needs on-chain
**identity** (who the payee is, and which wallet they control), so the integration implements the
**Identity Registry** and links it to PayeeLock:

| File | Role |
|---|---|
| `contracts/src/erc8004/IdentityRegistry.sol` | Spec-compliant ERC-8004 Identity Registry: ERC-721 + URIStorage; `register()` / `register(uri)` / `register(uri, metadata[])` minting incremental `agentId`; `setAgentURI`; `getMetadata`/`setMetadata`; reserved `agentWallet` key (seeded to owner, changed only via `setAgentWallet` with a SINGLE-USE EIP-712 signature from the **new** wallet — EOA via ECDSA or contract via ERC-1271 — bound to the agent's current `owner` and a per-agent `nonce`, and cleared on every transfer); events `Registered` / `URIUpdated` / `MetadataSet`. |
| `contracts/src/PayeeIdentityBinder.sol` | Links a PayeeLock `payeeId` ⇄ ERC-8004 `agentId`. `bindIdentity` (attester-only) requires the agent's wallet to equal the active payout. `confirmPayee(payeeId)` re-checks **live**: registered + active + unexpired binding whose payout still equals the agent wallet. |
| `contracts/script/DeployIdentityRegistry.s.sol` | Approval-gated deploy of the two contracts, linked to an already-deployed `PayeeRegistry`. |
| `contracts/test/erc8004/IdentityRegistry.t.sol` (19) · `contracts/test/PayeeIdentityBinderTests.t.sol` (9) | Positive + negative coverage. |

**Design choice — additive, not a core rewrite.** The verified `PayeeRegistry` / `PaymentRouter`
(the 61 core contract tests, pinned solc 0.8.36, the attester-authorization fix) are **unchanged**; the ERC-8004 suites add 28 tests for a current total of **89/89**.
ERC-8004 identity is layered on top: the payer / web app / verifier calls `binder.confirmPayee()`
*before* paying to confirm the payee's identity through ERC-8004. This keeps the deadline-critical
settlement contract byte-for-byte as reviewed.

## Local verification (Jennifer, 2026-12-05 — not independent review)

- `forge build --root contracts` → exit 0 (solc 0.8.36, evm prague, via_ir).
- `forge test --root contracts` → **89 passed / 0 failed** (61 pre-existing + 19 Identity + 9 Binder).
- Key negative cases proven: reserved-key writes rejected; `setAgentWallet` rejects wrong signer /
  expired deadline / non-owner / zero wallet; transfer clears the wallet; bind rejects wallet
  mismatch / non-attester / unregistered payee / double-bind; **`confirmPayee` flips to false after a
  payout rotation** (the live check works).

## Residuals / honest caveats (for Lucy + owner)

1. **Organizer confirmation still required.** PAY-03 reads ERC-8004 as *"required … under Suggested
   Technologies"* — an ambiguity this code cannot resolve. Submitting on the strength of this
   integration still needs the organizer to accept it (owner action).
2. **No settlement-time enforcement.** `PaymentRouter` does **not** call `confirmPayee` (that would
   change the verified contract and require re-review). Confirmation is an additive pre-payment check.
   Wiring it into settlement is a documented V2 option, not done here.
3. **`setAgentWallet` EIP-712 layout is a spec-faithful interpretation.** The ERC fixes the
   mechanism (EIP-712 for EOAs / ERC-1271 for contracts); this contract pins the typehash
   `SetAgentWallet(uint256 agentId,address owner,address newWallet,uint256 nonce,uint256 deadline)`
   — owner- and nonce-bound and single-use (see *Adversarial self-review + independent review*). The
   exact payload should still be checked against the final ERC text before submission.
4. **Scope.** Only the Identity Registry is implemented. Reputation/Validation registries and the
   off-chain registration-file schema are out of scope for identity confirmation.
5. **No web/verifier wiring yet.** `confirmPayee` is a contract view; surfacing it in the web app and
   the Python receipt verifier is follow-up work.
6. **ERC-8004 is Draft.** Interface details can still change upstream.

These are Jennifer's own tests, **not** an independent review. Lucy to verify; owner to decide
submission.

## Adversarial self-review + independent review (2026-12-05) — applied

A 6-lens adversarial pass (Jennifer's own session — a hardening pass, **not** independent review)
found three issues (below). **Lucy's independent review (Codex, 2026-12-05) then returned FAIL**,
escalating the third — the `setAgentWallet` replay window, which the self-review had accepted as a
documented "low" — to a must-fix cross-transfer replay. It is now fixed. All are fixed in the candidate:

- **IdentityRegistry `_safeMint` → `_mint` (medium).** `_safeMint` ran the ERC-721 receiver
  callback *before* the `agentWallet` seed, so a reentrant transfer during registration could
  leave a transferred token with a stale, attacker-set wallet (breaking "cleared on transfer").
  `_mint` removes the callback; registration is effectively non-reentrant and the seed/clear
  invariant holds. Regression test `test_register_fromNonReceiverContract_succeeds` added.
- **`confirmPayee` scoped honestly (medium).** NatSpec + this doc now state precisely what
  `confirmed==true` proves: a TRUSTED attester bound payeeId↔agentId AND the self-asserted
  ERC-8004 agent's current wallet equals the active payout. It is **not** a vetted real-world
  identity, **not** a name match (the registry's `nameCommitment` is not read), and does **not**
  prove the NFT owner equals the payout. A relying party must not read more into the boolean.
- **`setAgentWallet` cross-transfer replay — FOUND BY INDEPENDENT REVIEW, now FIXED (was "low").**
  The original EIP-712 authorization bound only `(agentId, newWallet, deadline)` — no nonce, no
  owner — so a still-within-`deadline` signature could be replayed by a LATER NFT owner to re-set
  the wallet after a transfer-clear or an unset (Lucy, 2026-12-05). Fixed: the signed payload now
  binds the agent's current `owner` and a per-agent `nonce`; the nonce is consumed on success and
  bumped on transfer/unset; the wallet is cleared on every transfer (self-transfer included). Each
  authorization is single-use. Regressions: `test_setAgentWallet_replayAcrossTransfers_reverts`,
  `test_setAgentWallet_replayAfterUnset_reverts`, `test_setAgentWallet_nonceIsSingleUse`,
  `test_selfTransfer_clearsAgentWallet_andBumpsNonce`.
