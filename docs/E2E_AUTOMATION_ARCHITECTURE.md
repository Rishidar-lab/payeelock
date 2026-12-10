# PayeeLock — docs/E2E_AUTOMATION_ARCHITECTURE.md — E2E Automation Architecture

Date 2026-11-23. Branch `automation/e2e-harness` (isolated from the verified baseline at `d49c77b`).

## Entry points

| Command | Mode | Effect |
| --- | --- | --- |
| `./scripts/payeelock-e2e.sh --network anvil --mode full` | LOCAL | Anvil lifecycle + 55/55 Foundry + scenarios A–E + verifier 23/23 + independent receipt check + evidence |
| `./scripts/payeelock-e2e.sh --network aevum --mode preflight` | TESTNET_PREFLIGHT | Read-only RPC/token/gas/signer checks; no broadcast |
| `./scripts/payeelock-e2e.sh --network aevum --mode execute --manifest <approved>` | TESTNET_EXECUTE | Approval-gated; BLOCKED without approved manifest + external signer |
| `./scripts/verify-evidence.sh --run-id <id>` | VERIFY | Read-only receipt/event/balance reconciliation; exit 0/1/2 |
| `./scripts/export-evidence.sh --run-id <id>` | EXPORT | Sanitized archive + SHA-256 outside repo |

## Components

- `automation/runner.py` — deterministic orchestrator; journal; budget checks.
- `automation/manifest_guard.py` — manifest validation + `BudgetLedger` (caps enforced before each signature/broadcast).
- `automation/signer.py` — isolated signer boundary: no key material, allowlist-only, external human-controlled command (`PAYEELOCK_SIGN_COMMAND`).
- `automation/independent_verifier.py` — read-only verifier: chain, receipt, PaymentSettled event, EIP-712 digest, two-hop tUSD8 Transfer evidence (payer→router→payout), exit 0/1/2.
- `automation/evidence_export.py` — tar.gz + SHA-256 + transfer instructions.
- `automation/EXECUTION_POLICY.md`, `EXECUTION_MANIFEST.schema.json`, `SCENARIO_MATRIX.md`, `SIGNER_BOUNDARY.md`, `RECOVERY_POLICY.md`, `manifest.example.json`.
- `evidence/runs/<run_id>/` — journal.jsonl, deployment, invoices, scenario logs, summary, verification, test outputs.

## Design rules

1. LLM text is NEVER proof: success comes from receipt status + event logs + independent checks.
2. No key material in agent context: local Anvil uses `--unlocked --sender <public address>`; testnet uses an external human-controlled signer command.
3. Cap enforcement in code: chain ID 44005, gas ≤0.05 tQDAY, transfers ≤1.00 tUSD8, single ≤2.50, tx ≤12, allowlists.
4. Journal-first recovery: PENDING/AUTHORIZED/SIGNED/BROADCAST/MINED/VERIFIED/FAILED/INCONCLUSIVE/SKIPPED; tx hashes recorded immediately; resume from verified on-chain state.
5. Two-hop router custody (INV-C1) verified in the receipt, not assumed.
6. Negative cases executed locally; intentionally reverting testnet tx only with explicit manifest inclusion.

## GATE status

- GATE 0 baseline: PASS (HEAD d49c77b verified).
- GATE 1 local automation: PASS (`local-e2e-final`: all scenarios correct, independent receipt PASS).
- GATE 2 signer isolation: PASS (no key inputs; TESTNET_EXECUTE blocks without manifest + external signer).
- GATE 3 testnet preflight: PASS (offline report `evidence/runs/preflight-final/preflight.json`).
- GATE 4 owner approval: **STOP** — no manifest approved, no signer configured, no wallet funded.
- GATES 5–7: NOT RUN.

## Honesty

LOCAL evidence is not Aevum evidence. No testnet tx has been signed or broadcast. Not an audit; no quantum-resistance claim.
