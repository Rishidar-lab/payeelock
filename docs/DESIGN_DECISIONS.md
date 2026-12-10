# PayeeLock — docs/DESIGN_DECISIONS.md — Design Decisions (§20)

## Why (from prior research, non-definitive)

Jen's independent 8-concept comparison scored PayeeLock-like concepts on a
Confirmation-of-Payee design; PayeeLock was the winner in the independent scoring.
Jen's doc was not locally accessible; this document follows the prompt constraints
(§5–§26) and is explicit about what was decided by design.

## Key decisions

1. **Confirmation of Payee enforced at settlement** (§5): the invoice is bound to
   payeeId + bindingVersion + payout and validated by the router at settlement.
   Not merely a wallet warning.

2. **EIP-712 invoices, not OTP/OTP2** (§9): EIP-712 typed-data signatures over the
   PaymentRouter domain (`name = PayeeLock, version = 2, chainId = 44005,
   verifyingContract = PaymentRouter`). EIP-2612/3009/Permit2/x402 not assumed —
   not depended on (§2).

3. **Registry-checked bindings (§5)**: the registry appends binding versions;
   the router validates `bindingVersion == activeVersion` (§7 step 7, §6).

4. **Timelock on rotation** (§6): `TIMELOCK_SECS = 86400` production (constructor
   param; local tests use 3600 with a clear "LOCAL TEST" label).

5. **Assurance levels enumerated (§5)**: L0/L1/L2/L3 stored as `assuranceLevel`;
   L1 "only if actually verified" is documented but not implemented as legal
   identity; L2/L3 out of scope.

6. **tUSD8 via SafeERC20** (§7): `safeTransferFrom`/`safeTransfer` only; no
   admin sweep; no `WETH`-style functionality.

7. **Descriptive PaymentSettled event** (§10): indexed digest/payeeId/payout +
   non-indexed payer/token/amount/bindingVersion/attester/settledAt/commitment.
   Settlement commitment = `keccak256(abi.encode(digest, payeeId, bindingVersion,
   payout, token, amount, payer))` (verified by unit tests + web app).

8. **Event/topic limits** (EVM language limit): 3 indexed args per event (topic0 + 3) —
   PaymentSettled declares 3 indexed; rest non-indexed.

9. **Verifier architecture** (§11): Python stdlib + pycryptodome (keccak);
   receives tx hash + invoice JSON; validates receipt, event args, digest,
   commitment, Transfer evidence, exit codes 0/1/2 (documented semantics).

10. **Web app**: React + Vite + viem; injected-wallet integration (MetaMask);
    ABIs generated from `contracts/out` (solc artifacts); all screens testnet-only.

11. **Agent**: deterministic agent + 5 cases (§13); Live LLM NOT VERIFIED.

12. **Lazy period reset** (§8, §25, T20e): agent period caps are enforced
    lazily at spend time — an approximation allowing ~2× periodCap across a
    period boundary (documented in THREAT_MODEL.md and KNOWN_LIMITATIONS.md).

13. **Mock-token local testing** (§16): MockTUSDToken mirrors on-chain tUSD8
    (symbol/decimals/totalSupply); labeled LOCAL TEST ONLY; never deployed on
    Aevum Testnet as "the official token".

14. **Restricted scope changes via constructor** (§2, §6): testnet deploy passes
    `chainId = 44005` after asserting `eth_chainId == 44005`; the constructor
    validates it at deploy time (`require(block.chainid == AEVUM_CHAIN_ID)`).

15. **Honest-limit defaults**: no production audit; no quantum claims; no archival
    EIP-1271 proofs (§9); verifier reports INCONCLUSIVE without archive access.

## Superseded ideas (not used)

- Approval-token flows (OTP2/Permit2) — not assumed available on Aevum (§2).
- EIP-1271 archival signature validation — replaced by honest scope statement (§9).
- Elaborate web animations — dropped (§22 workload optimization).

## Traded off

- Single-wallet demo in the web app (§12) — operator trade-off for demo clarity;
  contracts support separate owner/agent wallets (grantAgent + payFor, §8).
- Period-cap approximation (§8) — honest residual, documented.
- No-superblock/weak attestation — L1 documented as not-a-legal-identity (§5).
