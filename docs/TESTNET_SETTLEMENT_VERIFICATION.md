# PayeeLock — signed testnet settlement verification procedure

**Author:** Jennifer (Claude Code), 2026-12-05 (UTC). **Status: PREPARED — NOT EXECUTED.**

This procedure is **blocked at two owner gates** and was not run by any agent:
- **Funding:** the deployer wallet `0xF9CC25cdE5b25a65D8415914bD3F6B068594a6bc` has **0 balance** on
  Aevum Testnet (chain 44005). The owner must fund it at the official faucet (PAY-01 / register).
- **Authorization:** signing / broadcasting testnet transactions requires explicit owner approval
  (prompt §24). No key is held or used by the agent.

Everything below is the exact sequence to run **once the owner funds + approves**. It produces the
on-chain evidence PAY-01 and PAY-03 require (addresses, tx hashes, receipts, `confirmPayee=true`,
independent verifier output).

## 0. Preconditions
- `PAYEELOCK_DEPLOYER_PRIVATE_KEY` set to the funded deployer key (owner-held; never committed).
- RPC `https://rpc-test.qday.info`, chain id `44005`, token tUSD8 `0x456569838f1d43009A91ebA4263147Afd7233483`.
- Build pinned: solc 0.8.36, evm prague, via_ir (foundry.toml).

## 1. Deploy the core (registry + router)
```
forge script script/DeployAevumTestnet.s.sol --rpc-url aevum_testnet --broadcast
```
Record `PAYEELOCK_REGISTRY` and `PAYEELOCK_ROUTER` from the printed manifest; put them in the web
`aevum-testnet-manifest.json` (fixes PAY-01's blank registry/router fields).

## 2. Deploy the ERC-8004 layer (identity + binder)
```
PAYEELOCK_REGISTRY=<registry-from-step-1> \
forge script script/DeployIdentityRegistry.s.sol --rpc-url aevum_testnet --broadcast
```
Record `ERC8004_IDENTITY_REGISTRY` and `PAYEE_IDENTITY_BINDER`.

## 3. Establish the payee identity + binding (Confirmation of Payee)
1. **Payee registers an ERC-8004 agent** from the payout wallet: `IdentityRegistry.register(agentURI)`
   → `agentId` (the agent's `agentWallet` is seeded to the payout wallet).
2. **Attester registers the payee** in PayeeRegistry: `registerPayee(payeeId, payout, signer, …)`.
3. **Attester binds identity:** `PayeeIdentityBinder.bindIdentity(payeeId, agentId)` — reverts unless
   `getAgentWallet(agentId) == activeBinding.payout`.
4. **Confirm:** `PayeeIdentityBinder.confirmPayee(payeeId)` returns `confirmed == true`.

## 4. Settle one end-to-end payment (OR-3 / OR-4)
1. Payee signs an EIP-712 `Invoice` (payeeId, bindingVersion, payout, token, amount, payer, …).
2. Payer approves tUSD8 to the router and calls `PaymentRouter.payInvoice(invoice, signature)`.
3. Capture the `PaymentSettled` event (invoiceDigest, payeeId, payout, amount, settlementCommitment).

## 5. Independent verification (evidence for review)
- Run the Python receipt verifier against the settlement tx:
  `python3 -m verify_payment <txHash> <invoice.json>` → expect all checks pass (the existing 35-check
  suite semantics; exit 0).
- Re-read `binder.confirmPayee(payeeId)` post-settlement → still `true`.
- **Capture for the submission / Lucy:** chain id 44005; registry/router/identity/binder addresses;
  the register + bind + settle tx hashes and receipts; the `PaymentSettled` args; `confirmPayee`
  output; verifier stdout. Store under `evidence/` with UTC timestamps.

## 6. What this does NOT do
- It does not bypass the funding or approval gates.
- It does not modify the verified settlement path; `confirmPayee` is a pre-payment identity check.
- Organizer acceptance of the ERC-8004 integration (PAY-03) is a separate owner action.
