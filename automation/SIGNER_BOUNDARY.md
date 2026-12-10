# PayeeLock — automation/SIGNER_BOUNDARY.md — Signer Isolation Boundary

Date 2026-11-23. Verdict: **PASS — no key material is accessible to the coding agent.**

## Architecture

```
Agent / orchestrator  --->  Manifest validator + budget guard  --->  ALLOWLISTED request
                                        |
                                        v
                       External human-controlled signer command
                       (PAYEELOCK_SIGN_COMMAND, env-provided)
                                        |
                                        v
                            Aevum Testnet RPC (broadcast)
```

- The orchestrator **never accepts, stores, generates, logs, or exports a private key**.
- `automation/signer.py` has no cryptographic key operations; it validates requests against the approved manifest allowlist and budget, then invokes an external command configured by the human owner.
- If `PAYEELOCK_SIGN_COMMAND` is unset, TESTNET_EXECUTE returns **BLOCKED** (no signing possible).
- Signing requests are built only from manifest fields — never from LLM prose or untrusted model output.

## Prohibited (enforced in code/policy)

- Arbitrary destination addresses (allowlist only).
- Arbitrary calldata / contract calls (expected transaction types only).
- Mainnet chain IDs (manifest chain_id must be 44005).
- Unlimited approvals (all approvals bounded by manifest caps).
- Reuse of personal/production wallets.
- Raw keys in prompts, stdout, logs, Git, or exported artifacts.

## Local mode exception

LOCAL/Anvil uses unlocked Anvil dev accounts via public address (`--unlocked --sender 0xf39F…b66`).
These are public test accounts with NO real value on a local chain. No key literal is used by the harness.

## GATE 2

SIGNER ISOLATION: **PASS** — the signer cannot perform arbitrary model-requested actions or bypass budget enforcement. Human-controlled signing remains required for all testnet broadcasts.
