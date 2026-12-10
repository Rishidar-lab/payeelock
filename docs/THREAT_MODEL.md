# PayeeLock — docs/THREAT_MODEL.md — Threat Model (Aevum Builder Challenge #1)

PayeeLock MVP — threat model and security posture (§20, prompt §20–§26).

## Assets

1. **Settlement authority** — the right to move tUSD8 from the payout address:
   the PayeeRegistry binding + signed invoice.
2. **Spending authority** — agent grants on the router.
3. **Identity binding integrity** — payeeId → payout/signer mappings.
4. **Token custody accounting** — tUSD8 held by the router.
5. **Verification integrity** — receipts/events used by the verifier.

## Threat actors

1. **Hostile payer / merchant** — tries to redirect a payment:
   - Poisoning the payout address in the invoice (§13 CASE B) → rejected by
     `binding.payout == invoice.payout` (§7 step 8).
   - Reusing/altering a signed invoice (§13 CASE C) → rejected by signature (§7 step 9).
   - Replaying an authorized invoice (§13 CASE E) → rejected by `_settled[digest]` (§7 step 10, INV-C4).
2. **Prompt-injected agent** (§13 CASE D) — proposes payments to a different
   address; on-chain enforcement rejects (scope/version/payout/signature checks).
   A prompt cannot override grant limits — enforced on-chain, not by LLM prompt (§8).
3. **Impostor attester** — tries to register a new binding for a payeeId.
   Mitigation: explicit attester authorization (§5); de-dupe via binding versions.
4. **Greedy agent** — spends beyond limits (§8): per-invoice cap, period cap,
   payee scope, min assurance, grant expiry, explicit revocation. Residual risk
   (honest-but-malicious merchant within limits) is documented honestly
   (docs/KNOWN_LIMITATIONS.md).
5. **Token misbehavior** — blacklisted/paused/fee-on-transfer token, unexpected
   callbacks (§7, adversarial tests X01–X03). Mitigations: SafeERC20, balance-delta
   checks, nonReentrancy, checks-effects-interactions (INV-C1).
6. **Verifier attacker** — forges events / reverts, stale providers, corrupted RPC.
   Verifier reports PASS/FAIL/INCONCLUSIVE; never trusts submission.
7. **Signature-attack** — high-s signatures, zero/recovered-address failures
   (T10, X08–X09).
8. **Registry mutation attacker** — unauthorized registry operations
   (authorize/revoke/register/rotate) — auditable events; attester revocation.

## Key invariants (§14)

- **INV-C1** — valid settlement: net-zero router balance (and the exact amount moved).
- **INV-C2** — donations inert; no router-withdraw path.
- **INV-C3** — exact transfer per invoice.
- **INV-C4** — digest settles at most once.
- **INV-C5** — agent spending within period limits (approximation documented).

## Honest residual risks (§20)

- No real KYC/KYB (L0/L1 claims are attestation, not legal identity — §5).
- No guaranteed fraud prevention (§20: trust model).
- No quantum-resistant signatures; no EIP-1271 archival validity claims (§9).
- No mainnet readiness; no multi-chain settlement (§20).
- No production audit (M-FIN).
- Token donation to the router is inert (INV-C2) — by design.
- Approximate period caps (§8, §25).
- Historical signature validity is reported INCONCLUSIVE without archive access (§9, §11).
- Demo uses a single wallet for payer/payee/agent (simplification, §12).

## Defense-in-depth notes

- All router validations revert BEFORE consumption (atomic, §7 step 12).
- `nonReentrant` on entry points (X07).
- No admin sweep function (§7).
- Direct payer path uses real token allowance only (§8).
- Agent holds no owner funds (§8).
- Owner allowance constraint (§8).
- "Router-as-payee" and "zero payout" edge cases rejected (§7, §14 X15).

## Verifier adversarial coverage

Verifier + T-suite: T01–T20 + T11–T20 + additional adversarial coverage
(paused/blacklisted token, fee-on-transfer, nonce collisions, competing
settlements, reentrancy, high-s, zero-recovery, stale provider, wrong chain,
wrong decimals, donation, grant-changed-mid-flight, stale attester, revoked
grant, expired grant) — see docs/TEST_MATRIX.md.
