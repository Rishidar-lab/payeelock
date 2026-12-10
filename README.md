# PayeeLock — Aevum Builder Challenge #1 (Project Aevum-PayeeLock-2026)

PayeeLock: payee-signed, version-bound invoice authorization enforced during
on-chain payment settlement. Confirmation of Payee MVP for QDay Aevum Testnet
(chain 44005).

> **Status (2026-11-30 UTC):** local MVP complete and re-verified (Foundry 61/61, verifier 35/35,
> automation 22/22 incl. signer-boundary 12/12, web build, Anvil lifecycle A–E). **Not yet deployed to Aevum Testnet** —
> no testnet addresses or transactions exist yet. > (testnet deployment pending).

## Quick start (contracts)

```sh
cd contracts
forge build
forge test
```

Clean-clone reproduction (Gate L, prompt §17):

```sh
git clone --recurse-submodules <repo-url> <dir>
cd <dir>/contracts && forge build && forge test          # 61 tests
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
