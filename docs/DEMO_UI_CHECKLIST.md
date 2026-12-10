# PayeeLock — docs/DEMO_UI_CHECKLIST.md — Demo UI Checklist (§8)

Web app UI checklist (§8) — verified during "COMPLETE AND VERIFY" (docs/UX_REVIEW.md + screenshots).

## Render checks (actual, via headless Firefox)

| # | Item | Status | Evidence |
| --- | --- | --- | --- |
| D-01 | Title "PayeeLock — Aevum Console" | PASS | WEB_APP_HOME.png |
| D-02 | Network banner: "AEVUM TESTNET — …chainId 44005 (QDay Aevum Testnet)" | PASS | WEB_APP_HOME.png |
| D-03 | 4 tabs: 1. Payee Registration / 2. Invoice Builder / 3. Payment Console / 4. Payment Receipt | PASS | WEB_APP_SCREEN_* |
| D-04 | Screen 1: wallet connect + "No wallet detected" honest state | PASS | WEB_APP_SCREEN_1_PAYEE_REGISTRATION.png |
| D-05 | Screen 1: payeeId fixture + binding table + "No active binding found" honest state | PASS | Same |
| D-06 | Screen 2: build/sign/export invoice buttons + fields | PASS | WEB_APP_SCREEN_2_INVOICE_BUILDER.png |
| D-07 | Screen 3: token state table (Symbol/Balance/Allowance), approve/pay/agent buttons | PASS | WEB_APP_SCREEN_3_PAYMENT_CONSOLE.png |
| D-08 | Screen 4: verify receipt, export evidence, status fields | PASS | WEB_APP_SCREEN_4_PAYMENT_RECEIPT.png |
| D-09 | Mobile viewport: same layout responsive | PASS | WEB_APP_HOME_MOBILE.png |
| D-10 | Footer: "Original code by Liena" honesty note | PASS | Home page |

## Functional checks (code-reviewed + unit-tested; no wallet here)

| # | Item | Status | Evidence |
| --- | --- | --- | --- |
| D-11 | Every button performs a real action or is disabled with reason | PASS (code review) | src/screens/* |
| D-12 | No fake balances | PASS | readToken('balanceOf') via RPC |
| D-13 | No mocked "paid" state | PASS | Receipt screen: real receipt or FAIL/INCONCLUSIVE |
| D-14 | Real transaction states (success/failure) from chain | PASS | getTransactionReceipt + status |
| D-15 | Honest disconnection: "Not connected" | PASS | Verified in renders |
| D-16 | Revert reasons displayed on failure | PASS (Payment Console catch blocks show viem errors) | PaymentConsoleScreen.tsx |

## Notes

- Render scripts: `web/render_check.py` — used `vite preview` (port 4199) + headless Firefox.
- To run the app locally: `cd web && npm install && npm run dev` (127.0.0.1:5173).
- React 18 + Vite 6 + viem 2.58.4.

## Correction and re-test, 2026-12-03 (branch `jen/payeelock-console-fix-20261203`)

D-11 above ("every button performs a real action", PASS by code review) was **wrong** for the build at `806868a`:

- Screens 2 and 3: the Connect button was `disabled={!wallet}`, so it could never be clicked. Neither screen was usable.
- `eth_sendTransaction` was sent without `from`; EIP-1193 wallets reject that.
- No check of the wallet's chain before sending; the "Checking network…" text was static.
- Amounts were shown as raw base units; no recipient confirmation; no duplicate-click guard; a wallet rejection was
  reported as "reverted"; nothing survived a reload.

Fixed in `web/src/payflow.ts`, `web/src/wallet.ts`, `web/src/screens/PaymentConsoleScreen.tsx`, `InvoiceBuilderScreen.tsx`.

| Check | How it is tested | Result |
| --- | --- | --- |
| Pure logic (six-decimal display, chain id, rejection vs revert, duplicate guard, invoice review, reload restore) | `cd web && npm test` | 8/8 |
| Built console in headless Chrome, **fake injected wallet + stubbed JSON-RPC** (no chain, no real wallet) | `python3 web/tests/console_browser_check.py <served dist url>` | 20/20 |

Not covered by either: a real wallet extension, the real Aevum RPC, screens 1, 2 and 4 end to end, and a physical phone.
