# PayeeLock — automation/RECOVERY_POLICY.md — Durable Run Journal & Recovery

## Journal

- Path: `evidence/runs/<run_id>/journal.jsonl` (append-only; one JSON object per line).
- Fields: `ts_utc`, `step`, `status`, `detail`, `tx_hash`, `nonce`.
- Statuses: PENDING, AUTHORIZED, SIGNED, BROADCAST, MINED, VERIFIED, FAILED, INCONCLUSIVE, SKIPPED.
- Tx hashes recorded immediately after broadcast (before receipt polling).

## Restart / resume

1. Load journal; determine last VERIFIED step.
2. Re-read on-chain state: receipt for known hash, current nonce, contract code, invoice settlement state.
3. If all agree with journal → resume from next PENDING step.
4. If any disagree → STOP for human review (do not blindly retry).
5. Completed payments are NEVER replayed (invoice digest check + journal).

## Uncertain broadcast

- Timeout → query known hash + nonce before retrying; NEVER resend blindly.
- Receipt status 0x0 → mark FAILED; halt downstream payment scenarios.
- RPC failure → INCONCLUSIVE; poll conservatively only while authorized.
- Duplicate log delivery → dedupe by (tx_hash, log_index).

## Recovery checklist

- [ ] Chain ID still 44005
- [ ] Deployer/agent public address matches manifest
- [ ] Known tx hashes reconciled with receipts
- [ ] Invoice digest `isSettled` state matches journal
- [ ] Budget ledger recomputed from on-chain transfers
- [ ] Evidence files intact (SHA-256 manifest)
