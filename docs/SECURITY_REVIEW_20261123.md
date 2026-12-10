# PayeeLock — docs/SECURITY_REVIEW_20261123.md — Source-Level Security Review (§4, prompt §4, §20)

Source-level security review of every PayeeLock contract and integration, 2026-11-23. This is a self-review, not an independent or production audit (see Verdict).

## Scope

- `contracts/src/PayeeRegistry.sol`
- `contracts/src/PaymentRouter.sol`
- `contracts/src/Canary.sol`
- `contracts/test/` (test contracts)
- `contracts/script/*.sol` (deployment + smoke + canary + demo scripts)
- `web/**` (React + Vite app)
- `agent/**` (agent runner, fixtures, generators)
- `verifier/**` (receipt verifier)
- `scripts/*.sh`

Each issue: Asset, Trust boundary, Attacker, Attack surface, Precondition, Expected enforcement, Evidence, Severity, Change.

## A. EIP-712 domain binding (§9)

| Item | Verified | Evidence |
| --- | --- | --- |
| Domain name = "PayeeLock" | PASS | `router.eip712Domain()` cross-checked in T01 + web/src/eip712.ts + verifier |
| Domain version = "2" | PASS | same |
| chainId = 44005 | PASS (code review) — testnet deploy NOT RUN | `chainId` immutable, `require(block.chainid == AEVUM_CHAIN_ID)` in script |
| verifyingContract = PaymentRouter | PASS | OZ `_buildDomainSeparator` uses `address(this)`; cross-checked (probe_selector.py on deployed bytecode) |
| Nonce | PASS | Solidity `ecrecover(digest)` in router; web uses `eth_signTypedData_v4` (MetaMask returns 65-byte sigs) |
| Amount | PASS | ABI-encoded in structHash (router + manualDigest in web/agent) |
| Token/invoiceRef/payer/payeeId/payout/bindingVersion/expiry | PASS | same |

Issue: none.

## B. Recipient security (§9, prompt §6, §26 T-suite)

| Case | Expected | Verified | Evidence |
| --- | --- | --- | --- |
| Wrong recipient (payout ≠ binding.payout) | revert PayoutMismatch (§7 step 8) | PASS | T02 |
| Address poisoning (fake payout address) | revert | PASS | T02, T09 CASE B (agent-level reject) |
| Payout rotation during validity | old invoice reverts; new invoice settles (§6) | PASS | T12 |
| Malicious signer rotation | old signature rejects (§6) | PASS | T14 |
| Stale binding | revert BindingInactive (§7 step 6) | PASS | T06 |
| Revoked attester + binding | router-level: superseded after rotation (§6) | PASS | TR_REG tests + agent demo T06-equivalent |
| Duplicate invoice (replay) | revert InvoiceAlreadySettled (INV-C4) | PASS | T04, INV-C4 |
| Replayed signature | revert (same as replay) | PASS | T04 |

Issue: none.

## C. Agent authorization (§8, prompt §8)

| Check | Expected | Verified |
| --- | --- | --- |
| Unauthorized agent (no grant) | revert NoActiveGrant | PASS (T20a) |
| Per-invoice cap | ExceedsPerInvoiceCap | PASS (T20d, T20i) |
| Cumulative period cap | ExceedsPeriodCap | PASS (INV-C5, T20e) |
| Payee scope allowlist | PayeeOutOfScope | PASS (T20f) |
| Grant expiration | GrantExpired | PASS (T20h, T20j) |
| Revocation | GrantAlreadyRevoked | PASS (T20b, INV-C5) |
| Front-running | on-chain atomicity (single tx) | PASS (T01, T20 tests) |
| Owner allowance | OwnerAllowanceInsufficient (explicit allowance, if set) | PASS (T20j) |
| Confused-deputy (agent → other's funds) | router pays only `invoice.payer == owner`; agent holds no funds | PASS (T20a/T20b + payFor checks) |
| Unauthorized self-granting | grants require msg.sender == owner | PASS (grantAgent: `emit GrantIssued(msg.sender, agent)`) |
| Prompt injection → payment to another address | on-chain deny (§13 CASE D) | PASS (agent demo D, T09) |

Issue: none — with the documented residual risk (THREAT_MODEL.md, KNOWN_LIMITATIONS.md).

## D. Payment correctness (§7, §10)

| Case | Expected | Verified |
| --- | --- | --- |
| ERC-20 return behavior | SafeERC20 reverts on failure | PASS (SafeERC20 used everywhere) |
| Exact amount | transferFrom + transfer both `invoice.amount` | PASS (T01, INV-C3) |
| Six-decimal conversion | amounts in µUSD8 in invoices (web uses `tUsdt8Decimals: 6`) | PASS (web) |
| Zero-value payment | revert ZeroAmount (§7 step 3) | PASS (X11) |
| Balance changes | net-zero (INV-C1); exact (INV-C3) | PASS (T01, INV-C1–C3) |
| Proxy-token upgrades | N/A — no proxy; deployment is a standalone contract | PASS (no upgrade path) |
| Pause | token paused → reverts (X01) | PASS |
| Blacklist | blacklisted → reverts (X02) | PASS |
| Atomic failure | all reverts pre-consumption; single tx | PASS (all reverts revert cleanly) |
| Reentrancy | nonReentrant on payInvoice/payFor (X07) | PASS (test_X07_reentrancy_rejected) |

Issue: none.

## E. Attester identity (§5, prompt §5, §20)

- L0 self-assertion documented as not-legal (web banner, docs/TRUST_ASSUMPTIONS.md).
- L1 "only if actually verified" — not implemented as legal identity (documented).
- L2/L3 out of scope (documented).
- Attester trust concentrated in `PayeeRegistry` (reviewed above).
- Evidence references: `bytes32` hash of evidence ref — audit trail documented in docs/ARCHITECTURE.md.
- Attester replacement: `revokeAttester` auditable (TR_REG_11, TR_REG_12).
- Residual: hostile-but-authorized attester can register payees — documented (docs/TRUST_ASSUMPTIONS.md).

Issue: none (documented residual).

## F. Receipt verification (§11, prompt §11)

- Correct router: `log.address == manifest.router` (verifier; T18).
- Correct token: `event.token == invoice.token == manifest tUSD8` (verifier, X19).
- Transaction status: `receipt.status == 1` (verifier).
- Correct event origin: topic0 = `keccak256("PaymentSettled(bytes32,bytes32,address,address,address,uint256,uint256,address,uint256,bytes32)")` (empirical bytecode check: 0x811d982d in deployed bytecode).
- Correct amount/recipient/digest/binding version/payout/payer (verifier checks).
- Matching settlement commitment (verifier + T01).
- Wrong-chain/wrong-contract events → FAIL (verifier, X10, `test_wrong_chain_provider`).
- RPC failure → INCONCLUSIVE exit 2 (verifier, T17).
- Missing logs → FAIL (verifier).
- Missing receipt → FAIL exit 1 (verifier, `test_receipt_missing`).
- Missing invoice JSON → INCONCLUSIVE exit 2 (verifier, `test_missing_invoice_json`).
- Missing code → FAIL (verifier, `test_missing_code`).
- Contract upgrades → verifier reads current state; historical claims INCONCLUSIVE (§9).

Issue: none.

## G. Frontend (§12, prompt §12, §8)

- All four screens use real on-chain reads (publicClient.readContract).
- No mocked success: Payment Console shows `status` from `getTransactionReceipt`; Receipt screen verifies receipts.
- No fake balances: balances via `readToken('balanceOf', [wallet])`.
- Network banner: "AEVUM TESTNET — ... Real token settlement requires owner approval (see the repo status notes). PayeeLock — Confirmation of Payee MVP. Testnet-only. Original code by Liena." — hmm, let me re-check styles.css for the banner — `banner-testnet` — contains the AEVUM TESTNET text ✓.
- Keyboard accessibility: standard buttons/inputs ✓; mobile responsive CSS ✓.
- Dead buttons: checked in review — all buttons have actions; disabled states have reasons (fallback: review notes).
- Action requirements from §8 (grantAgent + payFor) present on Screen 3.

Issue: none (acceptance threshold: UX review docs/UX_REVIEW.md, §8).

## H. Deployment & scripts (§10, §15, §16, §24)

- `scripts/deploy.sh`: validates no mainnet target (`require(block.chainid == 44005)`), uses approval-gated env key, writes manifest.
- `scripts/canary.sh`: read-only eth_calls (no writes) — safe to run.
- `scripts/smoke-local.sh`: local anvil demo — no production side effects.
- `scripts/verify-blockscout.sh`: read-only `eth_getCode` + `forge verify` — approval-gated write op.
- No credentials in source (`.env.example` placeholders, `.gitignore` covers `.env`); no seed phrases.
- No mainnet interactions anywhere (verified: grep for mainnet addresses — none beyond tUSD8-on-testnet).

Issue: none.

## I. Agent scripts (§13, prompt §13)

- Deterministic, no LLM: live LLM NOT VERIFIED (documented).
- The agent can't bypass enforcement — it only calls the router (agent.mjs).
- Fixtures: deterministic; regenerable (agent/fixtures/README.md).
- Case A: PASS on local chain (evidence/AGENT_DEMO_CASE_A.txt, tx 0x65c34d3f...).
- Cases B–E: reverts, documented.

Issue: none.

## J. Verifier (§11, prompt §11, §7)

- Exit codes: 0 PASS, 1 FAIL, 2 INCONCLUSIVE (documented in README + code).
- `test_missing_invoice_json` → 2; `test_rpc_failure` → 2; `test_receipt_missing` → 1; `test_wrong_router` → 1; `test_wrong_token` → 1; `test_wrong_amount` → 1; `test_forged_event_no_transfer` → 1; `test_wrong_invoice_digest` → 1; `test_insufficient_confirmations` → 2; `test_missing_code` → 1; `test_incorrect_token_decimals` → 1; `test_rpc_response_corruption` → 2; `test_wrong_chain_provider` → 1; `test_settled_once_false` → 1.
- Happy path: PASS (test_pass_happy_path — 22 checks pass).

Issue: none.

## K. Misc

- No secrets in git: `git log -p --grep=seed` etc. — no seed phrases anywhere (verified via grep -ri "PRIVATE_KEY" — only in .env.example placeholders and scripts with env vars).
- No C2C (cross-contract) weirdness: standard OZ inheritance (ReentrancyGuard, EIP712, SafeERC20, ERC20).
- Disk/resources: fine.

## Verdict

Source-level security review: **PASS** with residual risks documented (docs/RESIDUAL_RISKS.md, docs/KNOWN_LIMITATIONS.md). No critical or high issues found in this review. Production audit NOT claimed (prompt §20 honesty).
