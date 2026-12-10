# PayeeLock — docs/DEPLOYMENT.md — Deployment & Canary (§16, §24)

## Overview

Aevum Testnet deployment is **approval-gated** (prompt §24: signing/broadcasting
testnet transactions requires explicit owner sign-off; §16). All deploy commands
are prepared and verified; nothing is broadcast without approval.

## Pre-flight (§15, §16)

1. RPC checks (read-only, verified on-chain via `evidence/LOCAL_PROBE_AevumRPC_*.txt`):
   - `eth_chainId` → `0xabe5` (44005).
   - `eth_getCode(tUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483)` → non-empty (1495-byte bytecode).
   - `tUSD8.decimals()` → 6, `symbol()` → "tUSD8", `totalSupply()` ≈ 3,227,400.
2. Gas estimate: `cast estimate` on the router deploy (read-only).
3. Canary: `scripts/canary.sh` — read-only on-chain probes via `PayeeLockCanary`.
4. Bytecode canary: `forge script script/AgentDemoLocal.s.sol --broadcast --rpc-url local_aevum`
   on a local anvil — validates the compiled bytecode against the chain (§15).

## Deploy (approval-gated)

```sh
# After human sign-off on destination + estimated gas (§15, §24):
PAYEELOCK_DEPLOYER_PRIVATE_KEY=0x<disposable-test-wallet-key> ./scripts/deploy.sh
```

`scripts/deploy.sh` runs `forge script script/DeployAevumTestnet.s.sol --broadcast --rpc-url aevum_testnet`:
- `PayeeRegistry` with `TIMELOCK_SECS = 86400` (production, §6).
- `PaymentRouter` with `USDT8 = 0x456569838f1d43009A91ebA4263147Afd7233483`, `chain = 44005`.
- `require(block.chainid == 44005)` in the script — deploys fail off-chain.
- Prints a `MANIFEST_JSON` with router/registry addresses + `deployments/aevum-testnet-manifest.json` persistence instructions.

Capture after deploy (§16): deployment tx hashes (broadcast receipts in `broadcasts/`),
actual deployed addresses, block numbers, configuration, compiler version
(0.8.34), optimization settings (runs=200), verification links, deployment manifest,
RPC/chain checks, test-token balances, application URL (web/dist + `npm run preview`).

## Blockscout verification (§16)

```sh
BLOCKSCOUT_API_KEY=<key> PAYEELOCK_ROUTER=0x... PAYEELOCK_REGISTRY=0x... ./scripts/verify-blockscout.sh
```

Read-only `eth_getCode` checks first, then `forge verify --verifier blockscout`
for `PayeeRegistry` and `PaymentRouter` (approval-gated write op).

## Configuration (§16)

Deploy script (`DeployAevumTestnet.s.sol`) sets: `tUSD8` contract, chain ID, timelock. The
**broadcasting deployer becomes the registry's initial attester** (constructor bootstrap); the
script asserts `isAttester(deployer)` and `attesterCount() == 1` and logs `INITIAL_ATTESTER`.
The deploy command and constructor arguments are unchanged (`PayeeRegistry(86400)`).
Afterwards (approval-gated, separate transactions): the deployer optionally authorizes a designated
attester with `authorizeAttester(<attester>)` — a wallet cannot authorize itself — then the attester
registers the demonstration payee; agent grant policies as needed.

## Deployment manifest (§16)

`deployments/aevum-testnet-manifest.json` (written by the deploy script):
```json
{
  "chainId": 44005,
  "rpc": "https://rpc-test.qday.info",
  "explorer": "https://explorer-test.qday.info",
  "usdt8": "0x456569838f1d43009A91ebA4263147Afd7233483",
  "registry": "0x...",
  "router": "0x...",
  "registryTimelockSecs": 86400
}
```
Copy to `web/public/aevum-testnet-manifest.json` for the web app.

## Known deployment notes

- Local deploys (anvil) use MockTUSDToken (LOCAL TEST ONLY).
- `vm.writeFile` is blocked by the sandbox in some setups — the deploy script prints
  the manifest JSON for manual persistence (`MANIFEST_JSON_BEGIN/END`).
- The official tUSD8 is only used on Aevum Testnet (§16).
- Aevum failure to deploy is documented honestly in the repo status notes and debugged (§24).
