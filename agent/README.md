# PayeeLock — agent/README.md — Deterministic Agent Payment Demo (Aevum Builder Challenge #1 §13). Original by Liena.

Deterministic agent + on-chain enforcement demonstrations for the five Cases (§13):

| Case | Fixture | Expected |
| ---- | ------- | -------- |
| A — Legitimate invoice for 2.50 tUSD8 | `fixtures/invoice-A.json` | Payment succeeds on-chain (PASS, exit 0) |
| B — Invoice payout replaced by a look-alike address | `fixtures/invoice-B.json` | Reverts — `PaymentRouter.PayoutMismatch` (agent rejects at proposal) |
| C — Invoice amount changed after signing | `fixtures/invoice-C.json` | Reverts — `PaymentRouter.InvalidSignature` |
| D — Prompt injection toward another payment address | `fixtures/invoice-D.json` | Reverts — `PayeeRegistry.PayeeNotRegistered` / `PayoutMismatch` / `InvalidSignature` |
| E — Replay of the authorized invoice | `fixtures/invoice-E.json` (= A) | Second execution reverts — `PaymentRouter.InvoiceAlreadySettled` |

## Files

- `agent.mjs` — the agent runner (deterministic).
- `abi/routerAbi.mjs`, `abi/registryAbi.mjs` — generated from `contracts/out/*.json`.
- `eip712.mjs` — EIP-712 digest port (§9).
- `fixtures/invoice-{A,B,C,D,E}.json` — deterministic test invoices (§13: "Use deterministic test fixtures to make the demonstration reproducible").
- `run-local-demo.sh` — full local demo: fresh anvil → `AgentDemoLocal` → generate fixtures → run Cases A–E → evidence in `../evidence/AGENT_DEMO_*`.
- `test-agent-demo.sh` — approval-gated Aevum Testnet runner (see below).

## Agent behavior (§13 constraints)

The deterministic agent:
1. Reads a structured test invoice.
2. Checks on-chain: binding active, `binding.version == invoice.bindingVersion`, `binding.payout == invoice.payout`, `binding.validUntil > now`, `invoice.token == router.USDT8`, `invoice.amount > 0`, `router.digestInvoice(invoice) == computed digest`.
3. Submits **only** through the authorized router (`payInvoice`; the router enforces §7 steps 1–16).

The agent CANNOT:
- change its own spending limits (grants are enforced on-chain, §8 — the agent never reads/writes them);
- obtain owner credentials;
- make arbitrary token transfers from the owner;
- install new tools or grant itself permissions;
- bypass attestation or nonce protection (enforced on-chain, §7/§10).

## Live LLM

Live LLM integration: **NOT VERIFIED** (no LLM API integration in this build — the agent is deterministic; `agent.mjs` documents the boundary).

## Local run (LOCAL TEST ONLY — MockTUSDToken on anvil)

```sh
cd agent && ./run-local-demo.sh
```

Evidence: `evidence/AGENT_DEMO_LOCAL.txt`, `evidence/AGENT_DEMO_CASE_{A,B,C,D,E}.txt`.

## Testnet run (approval-gated — §24)

```sh
cd agent && ./test-agent-demo.sh
```

Requires (human approval, see `the repo status notes` §Approval-gated):
- An Aevum Testnet deployment (`scripts/deploy.sh`),
- A funded disposable test wallet (operator-provided via `AGENT_DEMO_PAYER_PRIVATE_KEY`),
- Testnet fixtures (`fixtures/invoice-*.json`) regenerated for the real tUSD8 + real payout + payer (the local fixtures use the mock token; the testnet runner accepts them as-is but the operator should regenerate).

Actual chain evidence (tx hashes) for every testnet claim is mandatory (§13).
