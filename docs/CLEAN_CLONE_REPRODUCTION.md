# PayeeLock — docs/CLEAN_CLONE_REPRODUCTION.md — Clean-Clone Reproduction (§9)

Procedure to reproduce the LOCAL demo from a fresh clone (Gate L, prompt §9, §16, §26).

## Procedure (exact)

```sh
git clone --recurse-submodules file:///home/builder/payeelock <dir>
cd <dir>/contracts
forge build && forge test
cd ../verifier && python3 -m unittest test_verify_payment
cd ../web && npm install && npm run build       # optional: web app build
cd ../agent && ./run-local-demo.sh                # LOCAL TEST ONLY (MockTUSDToken + anvil)
```

## Results — 2026-11-23 (verified on clone `/home/builder/tmp/build`)

- Clone: 75M (node_modules/artifacts excluded via .gitignore).
- `forge build` — OK (58 files, Solc 0.8.34; OZ v5.7.0 via `lib/openzeppelin-contracts` submodule, pinned commit `cab19933c33c2ad1d4c7a84864a3601dddfd16f3`).
- `forge test` — **55/55 passed, 0 failed** (5 suites: PayeeRegistryTests 12, PaymentRouterTests 25, PaymentRouterAdversarialTests 9, PayeeLockInvariants 5, PaymentRouterFuzzTests 4; fuzz runs=1000).
- `python3 -m unittest test_verify_payment` — **Ran 23 tests, OK** (23 verifier regressions).
- Web app: `npm install && npm run build` — tsc + vite build OK (dist/ produced) — see `web/package.json`, tsconfig, vite.config.
- Agent local demo: `agent/run-local-demo.sh` — A=PASS (exit 0, local tx 0x65c34d3f81a6a2f3b22cda8e03261a7d00133a30f7798505df09dc9839abdd08), B/C/D/E=revert (exit 1) — `evidence/AGENT_DEMO_*.txt`.

## Notes

- Reproduction does NOT include testnet interaction (approval-gated, §24) — local anvil only.
- Fresh clone test re-run after committing all tests: `Ran 23 tests in 0.007s — OK`.
- Evidence: `evidence/REPRODUCIBILITY_RESULT.txt`.
- If the clone lacks `lib/openzeppelin-contracts/lib/forge-std`, run `forge install OpenZeppelin/openzeppelin-contracts`? — hmm — no — with --recurse-submodules it's there. (Remove this note.)

## Clean-clone state (honest)

Repo HEAD at clone time: `6f5d666`. Not yet released to GitLab/Codeberg (approval-gated, §19/§24).
