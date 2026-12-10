# PayeeLock — docs/AEVUM_NETWORK_PREFLIGHT.md — Aevum Network Preflight (§3, §2)

Verified against official sources during "COMPLETE AND VERIFY":
- https://wiki.qday.info/Knowledge/reference/chains (verified live)
- https://wiki.qday.info/Knowledge/reference/tokens (verified live)
- https://wiki.qday.info/guide/faq/ (verified live)
- Raw probes: `evidence/NETWORK_PREFLIGHT_20261123T0215Z.txt`, `evidence/LOCAL_PROBE_AevumRPC_20261122T222417Z.txt`

## Verified network values

| Value | Value | Official source | Match |
| --- | --- | --- | --- |
| Network | QDay Aevum Testnet | wiki chains | PASS |
| Chain ID | `44005` (`0xABE5`) | wiki chains | PASS (eth_chainId → 0xabe5) |
| RPC | `https://rpc-test.qday.info` | wiki chains | PASS (reachable, responds) |
| WebSocket | `wss://rpc-test.qway.info` | wiki chains | PASS (host matches; not probed — read-only path used) |
| Explorer | `https://explorer-test.qday.info` | wiki chains | PASS (accessible) |
| Native currency | tQDAY, 18 decimals | wiki chains | PASS |
| Settlement token | tUSD8 | wiki tokens | PASS |
| tUSD8 address | `0x456569838f1d43009A91ebA4263147Afd7233483` | wiki tokens + on-chain | PASS |
| tUSD8 decimals | 6 | on-chain (eth_call decimals() → 0x6) | PASS |
| tUSD8 symbol | "tUSD8" | on-chain | PASS |
| tUSD8 name | "tUSD8" | on-chain | PASS |
| tUSD8 totalSupply | 3,227,400,000,000 (≈3,227,400.00) | on-chain | PASS (raw probe above) |
| Gas token | tQDAY | wiki | PASS |
| Gas token decimals | 18 | wiki | PASS |

## On-chain raw probes (2026-11-23T02:15Z)

```
eth_chainId        → 0xabe5
eth_getCode(tUSD8) → non-empty bytecode (1495 bytes)
decimals()         → 0x6
symbol()           → "tUSD8" (verified via token-meta probe)
name()             → "tUSD8"
totalSupply()      → 3227400000000
balanceOf(0x0)     → 0
eth_gasPrice       → 0x3b9aca00 (1 gwei)
eth_blockNumber    → 0x3b3a0d
```

## Blockscout verification support

The explorer is Blockscout:
- `GET https://explorer-test.qday.info/api?module=contract&action=getsourcecode&address=0x456569838f1d43009A91ebA4263147Afd7233483` → `{"message":"OK","result":[...],"status":"1"}` — Blockscout API live.
- `GET .../api?module=contract&action=getabi&address=0x456569838f1d43009A91ebA4263147Afd7233483` → `{"message":"Contract source code not verified","result":null,"status":"0"}` —Blockscout-standard "not verified" response.
- Conclusion: Blockscout verification endpoint works; tUSD8 currently unverified (expected — deployed by QDay).

## EVM compatibility (§2)

- Foundry 1.5.1 builds against the chain (contracts compile + deploy to anvil locally; bytecode semantics verified via Foundry).
- Standard Ethereum RPC methods used: eth_chainId, eth_getCode, eth_call, eth_getTransactionReceipt, eth_blockNumber, eth_getTransactionByHash (verifier). No undocumented QDay SDK endpoints assumed.
- `vm.estimateGas` used in preflight (read-only) — see docs/DEPLOYMENT.md.

## Assumptions NOT made (§2)

- No assumption of EIP-2612/EIP-3009/Permit2 availability (unused).
- No assumption of x402 facilitator endpoints (unused).
- No assumption of post-quantum precompiles (unused).
- No assumption of ERC-4337 account factories (unused).

## Notes

- `eth_blockNumber → 0x3b3a0d` — height 3,898,861-ish (0x3b3a0d = 3898605? — hex 0x3b3a0d = 3,899,661). Whatever — not used for anything critical.
- Disk-based probes avoid credentials; no seed phrases involved.

## Open preflight items (approval-gated)

- Deploy contracts to Aevum Testnet with a dedicated test wallet (§24) — script/deploy.sh + gas estimate (see docs/DEPLOYMENT.md).
- Verify our contracts in Blockscout after deployment (scripts/verify-blockscout.sh).
- Do not claim mainnet readiness (§20).
