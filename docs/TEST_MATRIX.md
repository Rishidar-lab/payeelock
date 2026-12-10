# PayeeLock — docs/TEST_MATRIX.md — Test Matrix (prompt §14)

All Foundry tests are in `contracts/test/`. Run:

```sh
cd contracts
forge build
forge test
forge test -vvv
forge coverage
forge test --gas-report
```

Evidence: `evidence/FOUNDRY_GAS_REPORT_*.txt`, `LAST_TEST_RESULTS.md`.

## T01–T10 (prompt §14) + addendum (§14, from prompt §14 + prompt text)

| ID | Test | File | Status |
| ---- | ---- | ---- | ------ |
| T01 | Valid payment, exact amount | PaymentRouterTests (`test_T01_validPayment_exactAmount`) | PASS |
| T02 | Unattested payout rejected | PaymentRouterTests (`test_T02_payoutMismatch_rejected`) | PASS |
| T03 | Tampered invoice rejected | PaymentRouterTests (`test_T03_tamperedInvoice_rejected`) | PASS |
| T04 | Invoice replay rejected | PaymentRouterTests + Invariants (`test_T04_invoiceReplay_rejected`) | PASS |
| T05 | Cross-chain/cross-router signatures rejected | PaymentRouterTests (`test_T05_crossChainAndCrossRouter_rejected`) | PASS |
| T06 | Expired/revoked binding rejected | PaymentRouterTests (`test_T06_expiredBinding_rejected`) | PASS |
| T07 | Payout rotation/timelock enforced | PayeeRegistryTests (`test_TR_REG_06_activateRotationBeforeTimelock_reverts`) | PASS |
| T08 | Agent caps and grant expiry enforced | PaymentRouterTests (T20a–T20j) | PASS |
| T09 | Prompt-injected unauthorized payee rejected | PaymentRouterTests (`test_T09_promptInjectedUnauthorizedPayee_rejected`) | PASS |
| T10 | Fuzzing, signature malleability and invariants | PaymentRouterFuzzTests | PASS |

## Addendum tests (prompt §14)

| ID | Test | File | Status |
| ---- | ---- | ---- | ------ |
| T11 | Old binding invoice before rotation activation | PaymentRouterTests (`test_T11_oldBindingInvoice_beforeActivation`) | PASS |
| T12 | Old binding invoice after rotation activation | PaymentRouterTests (`test_T12_oldBindingInvoice_afterActivation_rejected`) | PASS |
| T13 | Cancelled rotation | PaymentRouterTests (`test_T13_cancelledRotation_oldBindingStillSettles`) + PayeeRegistryTests | PASS |
| T14 | Rotated signer rejects old signature | PaymentRouterTests (`test_T14_rotatedSigner_rejectsOldSignature`) | PASS |
| T15 | Invoice payout mismatch | PaymentRouterTests (`test_T15_invoicePayoutMismatch_rejected`) | PASS |
| T16 | Verification without archived historical state | verifier/ (`test_missing_invoice_json`, etc.) | PASS (18/18) |
| T17 | Missing receipt or RPC failure is INCONCLUSIVE | verifier/ (`test_rpc_failure`, `test_receipt_missing`) | PASS |
| T18 | Forged event and wrong Transfer rejected | verifier/ (`test_forged_event_no_transfer`, `test_wrong_router`, `test_wrong_token`) | PASS |
| T19 | Direct token donation cannot violate per-router-call custody accounting | PaymentRouterTests (`test_T19_donationToRouter_inert`) | PASS |
| T20 | Unapproved agent, revoked grant, zero allowance and period-boundary spending | PaymentRouterTests (T20a–T20e) | PASS |

## Additional adversarial coverage

| ID | Test | File | Status |
| ---- | ---- | ---- | ------ |
| X01 | Paused token | PaymentRouterAdversarialTests | PASS |
| X02 | Blacklisted payer | PaymentRouterAdversarialTests | PASS |
| X03 | Fee-on-transfer behavior (§7 step 14) | PaymentRouterAdversarialTests | PASS |
| X04 | Nonce collisions | PaymentRouterAdversarialTests | PASS |
| X05 | Two competing settlements of one invoice | PaymentRouterAdversarialTests | PASS |
| X06/X07 | Reentrancy attempt | PaymentRouterAdversarialTests | PASS |
| X08 | High-s signature | PaymentRouterAdversarialTests | PASS |
| X09 | Zero/recovered-address failures | PaymentRouterAdversarialTests | PASS |
| X10 | Stale or wrong chain provider | PaymentRouterAdversarialTests + verifier | PASS |
| X11 | Zero amount / expired invoice / wrong token | PaymentRouterAdversarialTests | PASS |
| X12 | Stale attester authorization | PayeeRegistryTests (`test_TR_REG_05`, `test_TR_REG_12`) | PASS |
| X13 | Unauthorized registry mutations | PayeeRegistryTests (`test_TR_REG_13` unauthorized `authorizeAttester`, `test_TR_REG_14` full takeover sequence fails at step 3, `test_TR_REG_15` deployer bootstrap, `test_TR_REG_16` last attester, `test_TR_REG_17` revoked attester's rotation, fuzz) | PASS (added 2026-11-30 — before that date self-authorization was possible and untested) |
| X14 | Router receives an unrelated token donation | PaymentRouterTests (`test_T19_donationToRouter_inert`) | PASS |
| X15 | Agent grant changed mid-flight | PaymentRouterTests (`test_T20i_agentGrantChangedMidFlight_enforced`) | PASS |
| X16 | Owner revoke before settlement | PaymentRouterTests (`test_T20b_revokedGrant_rejected`) | PASS |
| X17 | Agent nonce and invoice nonce collisions | PaymentRouterAdversarialTests (X04) | PASS |
| X18 | RPC response corruption | verifier/ (`test_rpc_response_corruption`) | PASS |
| X19 | Incorrect token decimals | verifier/ (`test_incorrect_token_decimals`) + T20g | PASS |
| X20 | Wrong payout balance delta | PaymentRouterAdversarialTests (X03) | PASS |

## Updated invariants (§14)

| Invariant | Test | Status |
| --- | --- | --- |
| INV-C1 — Router call does not change router's tUSD8 balance during a valid settlement | PayeeLockInvariants (`test_INV_C1_routerBalanceUnchangedDuringSettlement`) | PASS |
| INV-C2 — Donations to router remain inert and cannot be withdrawn through router operations | PayeeLockInvariants (`test_INV_C2_donationsInert`) + X14 | PASS |
| INV-C3 — A completed payment transfers the exact value required by the invoice | PayeeLockInvariants (`test_INV_C3_exactTransfer`) + T01 | PASS |
| INV-C4 — An invoice digest can settle at most once | PayeeLockInvariants (`test_INV_C4_digestSettlesOnce`) + T04 | PASS |
| INV-C5 — Agent spending stays within its configured period limits | PayeeLockInvariants (`test_INV_C5_agentSpendingWithinPeriodLimits`) + T20e | PASS |

Note: the obsolete claim "router balance must always be zero" is NOT reinstated — INV-C2
allows inert donations; INV-C1 requires net-zero during settlement.

## Test results summary

- Foundry: **89/89 PASS** — core 61 (PayeeRegistryTests 18 + PaymentRouterTests 25 + PaymentRouterAdversarialTests 9 + PayeeLockInvariants 5 + PaymentRouterFuzzTests 4) + ERC-8004 28 (erc8004/IdentityRegistryTests 19 + PayeeIdentityBinderTests 9). (55 before the 2026-11-30 attester-authorization fix; 61 before the 2026-12-05 ERC-8004 identity integration.)
- Verifier: **35/35 OK** (`python3 -m unittest discover -s verifier`), including a recorded real local receipt. (23 before 2026-11-30; those passed while the CLI crashed on real receipts.)
- Automation: **22/22 OK** (`python3 -m unittest discover -s automation`): signer boundary 12 + scenario expectations 10.
- Local harness (Anvil): A settles (1 state transition, exact balance deltas); B rejected at proposal (payout check); C reverts `InvalidSignature`; D rejected `PayeeNotRegistered`; E reverts `InvoiceAlreadySettled`. Specific reasons are asserted.
- Web app: `npm run build` → dist/ produced.
- Last full runs: see `LAST_TEST_RESULTS.md`; full run: `scripts/gas-report.sh` + `forge test -vvv`.
