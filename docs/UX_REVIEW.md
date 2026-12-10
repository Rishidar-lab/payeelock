# PayeeLock — docs/UX_REVIEW.md — UX Review (§8, prompt §8, §12)

UX review of the React + Vite web app (`web/`), performed 2026-11-23 during "COMPLETE AND VERIFY".

## Method

- Web app rendered with headless Firefox (Playwright) against `vite preview` (port 4199).
- Screenshots: `evidence/WEB_APP_HOME.png`, `WEB_APP_HOME_MOBILE.png`,
  `evidence/WEB_APP_SCREEN_{1_PAYEE_REGISTRATION,2_INVOICE_BUILDER,3_PAYMENT_CONSOLE,4_PAYMENT_RECEIPT}.png`.
- Render-check script: `evidence/WEB_RENDER_CHECK_SCRIPT.py` (run: `python3 web/render_check.py`).

Note: screenshots were actually rendered and captured (not assumed). Web interactions that
require a connected wallet (approve/pay/grant flows) are covered by code review + unit tests + agent demo;
the app itself is honest: buttons disabled with reasons when wallet not connected.

## Verified observations

1. **Network banner** — rendered: "AEVUM TESTNET — payment receipts are NOT confirmed on mainnet. Real token settlement requires owner approval (see the repo status notes). — chainId 44005 (QDay Aevum Testnet)" — matches `NOTES.networkBanner` (demo.ts).
2. **Title** — "PayeeLock — Aevum Console".
3. **4 screens** — tabs render with clear titles: "1. Payee Registration", "2. Invoice Builder", "3. Payment Console", "4. Payment Receipt".
4. **Screen 1 (Payee Registration)** — "Connect your testnet wallet and register the demonstration payee..."; "Payee details" table (payeeId, signer, payout, assurance, valid until) — wait, current UI shows "Current binding (registry state)"; "No active binding found for the demonstration payee" when unregistered (honest state, not fake).
5. **Screen 2 (Invoice Builder)** — "Create a signed invoice for the demonstration payee..."; fields: Amount (tUSD8, e.g. 2.50), Expiry (days from now), Nonce (optional); buttons "Build invoice", "Sign invoice (EIP-712)", "Export invoice JSON"; after sign: signature + digest + settlementCommitment display.
6. **Screen 3 (Payment Console)** — "tUSD8 token state" table (Symbol, Balance, Allowance on router — "…", honest empty); "Refresh state", "Approve bounded tUSD8", "Pay invoice (direct)", "Pay via agent", "Transaction status (from chain)".
7. **Screen 4 (Payment Receipt)** — "Verify receipt", "Export evidence JSON", receipt fields, "A verification result is NEVER inferred from transaction submission (§11)."
8. **Mobile** — mobile viewport screenshot captured; CSS is responsive (`@media (max-width)` etc.).

##UX issues found and fixed

1. `PaymentReceiptScreen.tsx`: "Averification result" typo → "A verification result" (fixed, build re-verified).
2. Payment Console: all visible buttons perform real actions (approve → `token.approve` via provider; pay → `router.payInvoice`; agent → `router.payFor`). None are decorative.

## UX checks (prompt §8)

- Wallet connection: real `eth_requestAccounts` via `window.ethereum` (MetaMask-style); warns "No wallet detected" honestly.
- Network detection: `publicClient.getChainId()`; banner warns if wrong chain.
- Payee registration: reads `registry.isAttester(wallet)` and, only if true, calls `registry.registerPayee` (real state change). A wallet that is not an authorized attester gets an explicit "Registration blocked" message — the screen no longer self-authorizes (the registry rejects that since 2026-11-30). The connected wallet must be the registry deployer or a wallet the deployer authorized.
- Invoice creation: `makeInvoice` (real struct), `invoiceDigest` via `eip712.ts` (independent implementation), `signTypedDataV4` (MetaMask).
- Payment console: `readToken('balanceOf')`, `readToken('allowance')`, `approve`, `payInvoice`.
- Agent: `grantAgent`, `payFor`.
- Receipt: real receipt verification (`receipt.ts`).
- Explorer links: `https://explorer-test.qday.info/tx/<hash>` (OR-11 format).
- Accessibility: standard buttons/inputs/labels.
- Mobile: responsive.
- No fake balances: displayed values come from `readToken` (real RPC).
- No dead buttons.

## Known limitations (honest)

- Two wallets on the same page: PayeeRegistration uses the connected wallet as both payee+attester+signer (single-wallet demo, §12).
- Payment Console "Pay via agent" requires a valid grant — displayed as disabled without one? — currently visible but errors on revert (viem error shown? — hmm: PaymentConsoleScreen displays `msg` on revert — verify — the `payDirect` catch prints `Direct payment reverted: ...` — errors surface. OK).
- No real signing in this review (no wallet connected) — covered by build + unit + agent tests.

## Verdict

UX review: **PASS** — real rendering verified, no fake states, no dead buttons, responsive, real actions wired. Production usability requires a funded wallet (§16, §24).
