# PayeeLock — Aevum Builder Challenge #1 (Project Aevum-PayeeLock-2026)

PayeeLock: payee-signed, version-bound invoice authorization enforced during
on-chain payment settlement. Confirmation of Payee MVP for QDay Aevum Testnet
(chain 44005).

> **Status (2026-12-10 UTC):** local MVP complete and re-verified (Foundry 89/89, verifier 35/35,
> automation 22/22 incl. signer-boundary 12/12, web build, Anvil lifecycle A–E) — 146 checks total.
> **Not yet deployed to Aevum Testnet** — no testnet addresses or transactions exist yet (testnet deployment pending).

## Aevum Testnet deployment

> Filled by the maintainer after the approval-gated testnet deploy (see
> [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md)). Until then these are intentionally blank —
> no testnet transactions exist yet.

| Item | Value |
| --- | --- |
| Network / chainId | Aevum Testnet / 44005 |
| RPC | `https://rpc-test.qday.info` |
| Explorer | `https://explorer-test.qday.info` |
| tUSD8 token | `0x456569838f1d43009A91ebA4263147Afd7233483` |
| PayeeRegistry | `<fill: deployed address>` |
| PaymentRouter | `<fill: deployed address>` |
| IdentityRegistry (ERC-8004) | `<fill: deployed address>` |
| PayeeIdentityBinder | `<fill: deployed address>` |
| Settlement tx (case A, 2.50 tUSD8) | `<fill: tx hash + explorer link>` |
| Demo video | `<fill: link>` |

## Quick start (contracts)

```sh
cd contracts
forge build
forge test
```

Clean-clone reproduction (Gate L, prompt §17):

```sh
git clone --recurse-submodules <repo-url> <dir>
cd <dir>/contracts && forge build && forge test          # 89 tests
cd ../verifier && python3 -m unittest test_verify_payment   # 35 tests
```

## Full local end-to-end run (ephemeral Anvil, mock token — NOT Aevum Testnet)

Requires Foundry (`forge`, `anvil`), Node 22+, Python 3.12+; run `npm install` in `agent/` once.
Port 8545 must be free (the harness restarts only its own Anvil on that port); set
`PAYEELOCK_ANVIL_PORT=<port>` to use another port.

Attester model: the registry deployer is the initial attester; `authorizeAttester` requires an
already-authorized caller (no self-authorization). See `docs/TRUST_ASSUMPTIONS.md` for what the
flat attester set does and does not protect against.

```sh
./scripts/payeelock-e2e.sh --network anvil --mode full
```

Builds, runs the Foundry suite, deploys to a fresh local chain, runs agent scenarios A–E
(A settles; B/C/D/E are rejected), runs the verifier tests and independently verifies the
case-A receipt. Evidence is written to `evidence/runs/<run-id>/`. No keys are read or accepted.
Architecture and protocol: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md),
[docs/PAYMENT_PROTOCOL.md](docs/PAYMENT_PROTOCOL.md), [docs/THREAT_MODEL_FINAL.md](docs/THREAT_MODEL_FINAL.md).

## Quick start (web app)

```sh
cd web
npm install
npm run build   # tsc + vite build
npm run dev
```

## Quick start (verifier)

```sh
cd verifier
python3 verify_payment.py --help
```

## License

MIT — see [LICENSE](LICENSE). All implementation code is original work by Liena.
See [NOTICE.md](NOTICE.md) for third-party acknowledgements and dependency licenses.
