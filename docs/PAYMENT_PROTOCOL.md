# PayeeLock — docs/PAYMENT_PROTOCOL.md — Payment Protocol (§7, §9, §10)

## Invoice (§7, §9)

`PaymentRouter.Invoice` — required fields:

```
payeeId, bindingVersion, payout, token, amount, payer, invoiceRef, expiry, nonce
```

EIP-712 typed data (§9):

- Domain: `name = "PayeeLock"`, `version = "2"`, `chainId = 44005`, `verifyingContract = PaymentRouter`.
- Type hash: `Invoice(bytes32 payeeId,uint256 bindingVersion,address payout,address token,uint256 amount,address payer,bytes32 invoiceRef,uint256 expiry,uint256 nonce)` (§7).
- Digest: `keccak256(abi.encodePacked(0x1901, domainSeparator, structHash))`.
- `domainSeparator` = `keccak256(abi.encode(EIP712Domain type hash, keccak256("PayeeLock"), keccak256("2"), chainId, verifyingContract))` — mirrors OZ `EIP712._buildDomainSeparator` (verified empirically via deployed bytecode, §11).

The invoice MUST bind to the exact payout address and active binding version (§7, §8). `payeeId` alone is NOT sufficient (§6).

## Settlement flow (§7)

```
Payer  → PaymentRouter.payInvoice(invoice, signature)
          [validations 1–10: chain, token, amount>0, expiry, payer, active binding,
           version, payout equality, signature, digest-unused — all revert before consumption]
          [12] _settled[digest] = true (atomic)
          [13] SafeERC20.safeTransferFrom(payer → router, amount)
          [14] require(balanceOf(router) == balanceOfBefore) — meaningful delta
          [15] emit PaymentSettled(...)
          [16] _settlementCommitments[digest] = commitment
```

Commitment formula (mirrors router, verified by unit tests):

```
commitment = keccak256(abi.encode(invoiceDigest, payeeId, bindingVersion, payout, token, amount, payer))
```

## Settlement event (§10)

```
event PaymentSettled(
    bytes32 indexed invoiceDigest,   // topics[1]
    bytes32 indexed payeeId,         // topics[2]
    address indexed payout,           // topics[3]
    address payer,                    // data[0]
    address token,                    // data[1]
    uint256 amount,                   // data[2]
    uint256 bindingVersion,           // data[3]
    address attester,                 // data[4]
    uint256 settledAt,                // data[5]
    bytes32 settlementCommitment      // data[6]
)
```

Verifier topic0: `keccak256("PaymentSettled(bytes32,bytes32,address,address,address,uint256,uint256,address,uint256,bytes32)")`.

## Agent flow (§8)

```
Owner  → PaymentRouter.grantAgent(agent, perInvoiceCap, periodCap, periodSeconds, expiry, payeeScope, minAssurance)
Agent  → PaymentRouter.payFor(owner, invoice, signature)
          [checks: owner-issued grant, msg.sender == agent, invoice.payer == owner,
           grant expiry, revokedAt == 0, perInvoiceCap, payeeScope, minAssurance,
           owner allowance constraint, period cap]
          [then the same settlement flow as payInvoice]
```

## Reverts (§7–§10)

Every validation reverts before consumption (checked-effects order; atomicity via revert).

## Append-only evidence (§10)

- `_settled[digest]` — at-most-once per digest (INV-C4).
- `_settlementCommitments[digest]` — per-digest commitment (§10).
- `PaymentSettled` event (§10).
- `PayeeRegistry.getBinding(payeeId, version)` — historical bindings (§5, §10).

## Historical signature verification (§9) — honest scope

EOA signatures are validated **inside a successful on-chain transaction** (router recovery, §7 step 9).
Independently, the verifier re-derives the digest and signature validity; per prompt §9:

- "Do not claim archival signature validity based on a latest-state call."
- "Preserve the invoice digest, signature, signer and on-chain settlement evidence."
- "If independent proof is unavailable, report INCONCLUSIVE for that separate historical claim."
- "Do not silently convert uncertainty to PASS."

The verifier reports PASS/FAIL for on-chain settlement evidence and INCONCLUSIVE where archival state is unavailable (§11).
