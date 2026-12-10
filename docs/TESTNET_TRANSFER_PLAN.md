# PayeeLock — docs/TESTNET_TRANSFER_PLAN.md — Funding & Transfer Plan (PHASE 5/13)

Date 2026-11-23. **No test wallet is configured or funded** (env keys NOT SET; no public address provided).

## Funding prerequisites (human action)

1. Create a fresh dedicated test-only wallet (never a production wallet). Supply its **public address** only.
2. Visit https://faucet.qday.info/en or https://wiki.qday.info/guide/start/faucet.
3. Claim tQDAY for gas (per-address cooldown; brand-new 0-tQDAY wallets claim first gas at faucet.qday.info).
4. Claim tUSD8 (official 0x456569838f1d43009A91ebA4263147Afd7233483, 6 decimals) from the same faucet kit.
5. Verify balances publicly on https://explorer-test.qday.info.

No CAPTCHA bypass, no faucet-rate-limit evasion, no impersonation, no transfers from production accounts.

## Proposed budgets (require owner approval)

- Deployment gas: ~3,514,518 gas (~0.003515 tQDAY at 1 gwei).
- Cap: 0.05 tQDAY total gas; 1.00 tUSD8 total successful transfers; 2.50 tUSD8 single transfer; 12 transactions.
- Approvals bounded by manifest; no unlimited allowances.

## Evidence transfer (Ubuntu → phone, existing SCP/Tailscale workflow)

Prepared archive: `/home/builder/payeelock-evidence-local-e2e-final-20261123T025315Z.tar.gz`
Checksum: `/home/builder/payeelock-evidence-local-e2e-final-20261123T025315Z.SHA256SUMS.json`
Instructions: `/home/builder/payeelock-evidence-local-e2e-final-20261123T025315Z.TRANSFER.txt`

Destination is NOT assumed (do not guess phone IP, SSH port, or credentials). Exact source path + transfer template:

```sh
# After verifying the destination host and user:
scp /home/builder/payeelock-evidence-local-e2e-final-20261123T025315Z.tar.gz \
    <user>@<verified-tailscale-host>:/home/builder/
# On destination: verify SHA-256 against the checksum manifest.
```

Public GitLab/Codeberg publishing and DoraHacks submission remain separate approval gates.
