# PayeeLock — Reproducible Build (solc pin)

**Date:** 2026-12-01 · **Author:** Jennifer (Claude Code, Opus 4.8) · **Branch:** `jen/payeelock-solc-pin-20261201` (off candidate `1ce7add`)

## 1. The gap this closes

`contracts/foundry.toml` previously set `optimizer`, `optimizer_runs`, `via_ir` but **did not pin the
Solidity compiler**. The source pragma is floating (`pragma solidity ^0.8.28;` in `Canary.sol`,
`PayeeRegistry.sol`, `PaymentRouter.sol`), so `forge` ran with `auto_detect_solc = true` and silently
selected the **highest installed** patch ≥ 0.8.28 — here **0.8.36**. A reviewer on a machine with a
different solc set (e.g. only 0.8.28, or a future 0.8.40) would compile **different bytecode** from a
byte-identical source tree. For an on-chain hosting gate (Aevum / QDay) where the deployed bytecode is
the artifact under review, that is a real reproducibility defect.

## 2. The fix

`contracts/foundry.toml` `[profile.default]` now pins:

```toml
solc = "0.8.36"           # exact compiler version (was silently auto-detected)
auto_detect_solc = false  # fail loudly if 0.8.36 is absent instead of drifting
evm_version = "prague"    # evm version the verified build already resolved to
```

Nothing else changed — `optimizer = true`, `optimizer_runs = 200`, `via_ir = true`,
`bytecode_hash = "ipfs"`, `fuzz.runs = 1000` are unchanged. Source files and pragmas are **untouched**
(a floating pragma plus a build-level compiler pin is the idiomatic Foundry setup: the pragma keeps the
contracts reusable as a library, the pin makes *this project's* build deterministic).

## 3. Why 0.8.36

- It is the **exact compiler forge already auto-selected** for the verified candidate `1ce7add`
  (61/61 tests, Phase II). Pinning it therefore **locks in the already-verified build** rather than
  moving to a new one.
- It is the **latest installed patch** in the 0.8.x line on this host (svm: 0.8.24, 0.8.26, 0.8.34,
  0.8.36) → newest bug/security fixes.
- Determinism across the candidate range was **already established in Phase II**: solc **0.8.34 and
  0.8.36 produce byte-identical creation bytecode** for `PaymentRouter` and `PayeeRegistry`. That
  investigation is complete and is **not re-run here** (per directive). So the pin is robust: even a
  reviewer who only has 0.8.34 gets the same code bytes.

## 4. Evidence — pinning changed NO bytecode

Clean build **before** the pin (auto-detect → 0.8.36) vs **after** the pin, same worktree, `forge clean`
between. `sha256` of the compiled artifact `.bytecode.object` (creation) and `.deployedBytecode.object`
(runtime):

| Contract | creation sha256 | runtime sha256 | before == after |
|---|---|---|---|
| `PaymentRouter` | `c686d39e7be49f90697b1b269cc5a824816199efcc54628fa6687835e059a614` | `932bc305fd61c3ecf854ee9fb04c613c83d95e20d0b023c3f605ee876876bf50` | **identical** |
| `PayeeRegistry` | `f2850f616c72b129193fec5ac511b46f2db1fccba5119334a42105f6f593b243` | `a5f103b7b5569d718dc2c01be285fd407c33edc197b6031d7e2c3cc65527df82` | **identical** |

The `PaymentRouter` / `PayeeRegistry` creation prefixes (`c686d39e7be49f90697b`, `f2850f616c72b129193f`)
also match the hashes recorded in `PAYEELOCK_VERIFICATION_20261201.md` (Phase II), so the chain of
custody from Phase II → this pin is unbroken.

(`Canary.sol` yields no deployable bytecode — empty-object sha `e3b0c442…b855` — it is a non-deployed
marker/abstract contract; it has no bytecode to pin.)

**Compiler actually used after the pin:** `0.8.36+commit.8a079791` (both live contracts).

## 5. Tests after the pin (2026-12-01 baseline — current tree 89/89; +28 ERC-8004 tests added 2026-12-05)

```
Ran 5 test suites: 61 tests passed, 0 failed, 0 skipped (61 total)
  PaymentRouterTests / PaymentRouterAdversarialTests: 25 passed
  PayeeRegistryTests: 18 passed
  Fuzz (runs=1000): 4 passed
  + Invariants suite
```
Raw logs: `~/operation-logs/payeelock_pin_baseline_20261201.log` (before),
`payeelock_pin_verify_20261201.log` (after).

## 6. Reproduce

```bash
cd contracts
forge --version            # forge 1.5.1-stable
forge clean && forge build # uses solc 0.8.36 (pinned); errors if 0.8.36 is unavailable
# verify creation bytecode:
jq -r '.bytecode.object' out/PaymentRouter.sol/PaymentRouter.json | sha256sum
# -> c686d39e7be49f90697b1b269cc5a824816199efcc54628fa6687835e059a614
forge test -vv               # 89 passed / 0 failed (61 core + 28 ERC-8004, added 2026-12-05)
```

If `solc 0.8.36` is not installed, `svm install 0.8.36` (or let foundry fetch it) first; the pin makes a
missing/incorrect version a hard error rather than silent drift.

## 7. Scope / limits

- This pin guarantees **compiler-level** reproducibility (same source + same foundry profile + solc
  0.8.36 → same bytecode). It does **not** by itself prove the bytecode matches what is deployed on the
  Aevum testnet; that requires an on-chain `getCode` comparison, which is a separate owner/testnet step.
- `bytecode_hash = "ipfs"` is left as-is (default): the trailing CBOR metadata hash is retained, so the
  artifact still carries metadata. It was **not** switched to `"none"` because that would change the
  bytecode bytes and break the "no change" property proven in §4.


---

## ADDENDUM 2026-12-10 — dependency pinning + clean-clone metadata note

This repository builds against pinned submodules:
- `contracts/lib/openzeppelin-contracts` @ `cab19933` (OpenZeppelin 5.7.0).
- **forge-std is not a top-level dependency** — it resolves from OpenZeppelin's own nested submodule
  `lib/openzeppelin-contracts/lib/forge-std` @ `1801b054` (forge-std **v1.14.0**), via the auto-generated
  remapping `forge-std/=lib/openzeppelin-contracts/lib/forge-std/src/`. Clone with
  `git clone --recurse-submodules` (or `git submodule update --init --recursive`) so it is present.

**Clean-clone bytecode note.** The creation-bytecode sha256 recorded above (`c686d39e…`) includes the
trailing CBOR metadata, which under `bytecode_hash = "ipfs"` embeds build-path/metadata content and so
varies with where the repo is cloned. The **runtime executable code is identical** across clones:
PaymentRouter deployed-bytecode **code-minus-metadata sha256 = `88df9271d46af353…`** is the stable,
reproducible artifact (verified byte-identical between this release and the original verified checkout).
A clean clone built at a different path reproduces the same *code* with a different ~54-byte metadata
tail. For a fully path-independent full-bytecode hash, build with `bytecode_hash = "none"` (that changes
the bytes, so it is not the verified-config default). 89/89 tests pass at these pins.
