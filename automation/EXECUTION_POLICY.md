# PayeeLock — automation/EXECUTION_POLICY.md — Automation Execution Policy

Version 1.1 — 2026-11-23 (amended 2026-12-07: aggregate transfer cap 1.00→2.50 tUSD8, owner-approved). Binding policy for the E2E harness. No step may be executed outside this policy.

## 1. Chain and assets

- ONLY QDay Aevum Testnet, chain ID **44005** (`0xABE5`), RPC `https://rpc-test.qday.info`.
- ONLY official tUSD8 `0x456569838f1d43009A91ebA4263147Afd7233483` (6 decimals). No substitute tokens on Aevum.
- Local mode uses Anvil + MockTUSDToken, clearly labelled `LOCAL`/`ANVIL`, never presented as Aevum evidence.

## 2. Modes

| Mode | Signing | Broadcast | Notes |
| --- | --- | --- | --- |
| LOCAL | Unlocked Anvil accounts only (public address), no real value | Yes, on Anvil | Full lifecycle + negative cases |
| TESTNET_PREFLIGHT | NONE | NO | Read-only RPC checks + gas estimates |
| TESTNET_EXECUTE | Approved external signer only | Yes, only with approved manifest | BLOCKED until GATE 4 |
| VERIFY | NONE | NO | Read-only independent verification |
| EXPORT | NONE | NO | Packages sanitized evidence |

## 3. Wallet roles (separate identities)

1. Owner/deployer — deploys contracts, configures grants.
2. Payee — binding signer for EIP-712 invoices.
3. Payee attester — authorizes bindings.
4. Agent/delegate — calls `payFor` within an on-chain grant.
5. Independent verifier — read-only; no signing capability.

## 4. Signing boundaries

- No private key is accepted by any harness component, prompt, stdout, log, Git file, or exported artifact.
- The harness never constructs signing requests from untrusted LLM text; all requests are built from a validated manifest allowlist.
- TESTNET_EXECUTE requires an external `PAYEELOCK_SIGN_COMMAND` controlled by the human owner; if unavailable → BLOCKED.
- No arbitrary destinations, no arbitrary contract calls, no unlimited approvals, no mainnet chain IDs.

## 5. Budget caps (proposals — require owner approval)

- Maximum total gas: **0.05 tQDAY**.
- Maximum aggregate successful tUSD8 transfers: **2.50 tUSD8** (raised 1.00→2.50 per owner written approval 2026-12-07, PayeeLock Aevum demo only).
- Individual transfer limit: **2.50 tUSD8** per successful settlement.
- Maximum signed transactions: **12**.
- Caps enforced before every signature/broadcast, including worst-case remaining fees + pending transactions.
- The model cannot modify caps during execution.

## 6. Journal and recovery

Every step: PENDING → AUTHORIZED → SIGNED → BROADCAST → MINED → VERIFIED, or FAILED / INCONCLUSIVE / SKIPPED.
Tx hashes recorded immediately after broadcast. Restart resumes from verified on-chain state — completed payments never replayed.
On uncertain step: check receipt, nonce, contract state, invoice settlement state; if inconsistent → STOP.

## 7. Confirmation policy

A receipt is not finality. Report block + confirmations; require ≥1 confirmation by default; RPC failure → INCONCLUSIVE.
No claim of absolute finality. Bounded, rate-limited event queries.

## 8. Verification exit codes

`0` PASS · `1` FAIL · `2` INCONCLUSIVE. Never PASS on missing evidence.
Independent verifier requires NO wallet.

## 9. Gates

GATE 0 baseline · GATE 1 local automation · GATE 2 signer isolation · GATE 3 preflight ·
GATE 4 owner approval (STOP) · GATE 5 real execution · GATE 6 independent reconciliation ·
GATE 7 publication/submission (separate authorization).

## 10. Honesty

Not an audit. Not quantum-resistant. No mainnet. No fabricated tx hashes. Local Anvil hashes are never testnet proof.
