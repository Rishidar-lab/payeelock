# PayeeLock — Web app (§12)

A React + Vite app ("PayeeLock — Aevum Payment Console") for the Aevum Builder
Challenge #1 web screens:

1. **Payee Registration** — connect wallet; authorize + register the demonstration payee.
2. **Invoice Builder** — build and EIP-712 sign a 2.50 tUSD8 invoice bound to
   `payeeId` + `bindingVersion` + `payout` (§7, §9).
3. **Payment Console** — payer approves tUSD8 and executes `payInvoice`; agent
   section executes `payFor` (grantAgent + payFor, §8).
4. **Payment Receipt** — verify the actual receipt from the chain: emitting
   router, event arguments, settlement commitment, official tUSD8 `Transfer`
   evidence (§11, §10).

All screens are **AEVUM TESTNET ONLY** (chainId 44005). No mainnet, no
production mode (§12).

## Run (local, after `npm install`)

```sh
cd web
npm run dev        # http://127.0.0.1:5173
# or production build
npm run build      # dist/
npm run preview
```

## Requirements

- A MetaMask-style wallet on the **QDay Aevum Testnet (chainId 44005)**.
- For screens 1–3: an active deployment manifest at `web/public/aevum-testnet-manifest.json`
  (written by `scripts/deploy.sh` — approval-gated, see `the repo status notes` §Approval-gated).
- For screen 4: the settlement transaction hash from the payment console.

## Deployment manifest

```json
{
  "chainId": 44005,
  "registry": "0x…",
  "router": "0x…",
  "usdt8": "0x456569838f1d43009A91ebA4263147Afd7233483"
}
```

Place it at `web/public/aevum-testnet-manifest.json`. If missing, the app shows
`ROUTER_NOT_DEPLOYED` status and instructs to run `scripts/deploy.sh`.

## Verification status

- Gate E (all four screens function locally): **NOT RUN** (see `the repo status notes`).
- The app logic mirrors the independent Python verifier (`verifier/`); the web
  app itself cannot run a browser here — `npm run build` is the web gate.
- No mocked "paid" state: the receipt screen only shows real receipt data.

## Files

- `src/App.tsx` — screen nav + topbar/banners.
- `src/screens/*` — the 4 screens.
- `src/chain.ts` — viem public client + read helpers (router/registry/token).
- `src/wallet.ts` — `window.ethereum` integration (eth_requestAccounts, eth_sendTransaction, eth_signTypedData_v4).
- `src/eip712.ts` — invoice digest + settlement commitment (mirrors Solidity).
- `src/receipt.ts` — receipt parsing + verification.
- `src/abi/` — generated ABIs from `contracts/out/` (solc).

## Known notes

- `eth_signTypedData_v4` returns 65-byte signatures on MetaMask; 64-byte
  wallets are normalized to v=27 (`wallet.ts`).
- Demo uses a single wallet as payer/payee/agent for simplicity (§12); the
  contracts support separate owners and agents (grantAgent, payFor).
