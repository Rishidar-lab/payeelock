# PayeeLock — docs/OFFICIAL_REQUIREMENTS_MATRIX.md — Official Requirements Matrix (§2)

> **Update 2026-12-10:** host resolved to **public GitHub**; the entry is **solo, AI-assisted (disclosed in NOTICE.md)**. Current deploy / publish / submission status lives in the README "Aevum Testnet deployment" section; where this point-in-time matrix disagrees with the README, the README is authoritative.

Verified against current organizer pages during "COMPLETE AND VERIFY":
- https://qday.io/builder-challenge (QDay, 2026-11-23)
- https://qday.io/build
- https://wiki.qday.info/Knowledge/reference/chains
- https://wiki.qday.info/Knowledge/reference/tokens
- https://wiki.qday.info/guide/faq/
- https://dorahacks.io/hackathon/qday/detail

States: PASS / FAIL / UNKNOWN / BLOCKED / NOT RUN. Every non-trivial claim has evidence below.

## Competition basics

| ID | Requirement | Source | State | Evidence |
| --- | --- | --- | --- | --- |
| OR-1 | Solo or teams of 2–4 before the event | dorahacks.io/hackathon/qday/detail; qday.io | PASS | Project solo (the operator). Solo allowed. |
| OR-2 | New core development during Nov 16–Dec 11 build window | qday.io/builder-challenge, dora detail | PASS | Repo committed 2026-11-23 (within window); the repo status notes §0. |
| OR-3 | One end-to-end stablecoin payment flow | qday.io/builder-challenge | PASS (local); TESTNET PENDING | Local agent demo A (PASS, anvil); testnet NOT RUN (§10, §J). |
| OR-4 | Aevum Testnet settlement | qday.io/builder-challenge | NOT RUN | script/deploy.sh prepared (approval-gated, §24). |
| OR-5 | tUSD8 test stablecoin (ERC-20, 6 decimals) | wiki tokens | PASS | On-chain verified: decimals=6, symbol="tUSD8", name="tUSD8", totalSupply≈3,227,400.00 (evidence/LOCAL_PROBE_AevumRPC_20261122T222417Z.txt). |
| OR-6 | Public source repository | dora detail; qday.io/builder-challenge | PENDING (publish) | Host = public GitHub. Scrubbed release tree prepared; the maintainer performs the public push. |
| OR-7 | Functional deployment/demo or runnable artifact | qday.io/builder-challenge | PARTIAL | Local anvil demo works; web/dist built; testnet NOT RUN. |
| OR-8 | Architecture + workflow documentation | qday.io/builder-challenge | PASS | docs/ (12 files). |
| OR-9 | Accurate technical integration evidence | qday.io/builder-challenge | PARTIAL | Local evidence only (agent demo evidence); testnet evidence NOT RUN. |
| OR-10 | Security & trust controls | qday.io; dora "Safety, trust and controls" | PASS (local) | Full Foundry suite 89/89 (incl. adversarial X01–X20); THREAT_MODEL/KNOWN_LIMITATIONS. Testnet controls verified when deployed. |
| OR-11 | One-click wallet setup on Aevum | wiki chains | PASS | EIP-3085 params verified against wiki (§3). |
| OR-12 | Submit via DoraHacks platform | dora detail | PENDING (submission) | Registration + BUIDL filing are maintainer actions; paste-ready submission copy prepared. The GitHub host resolves the prior source-hosting question. |
| OR-13 | Deadlines: 11 Dec 08:00 UTC (16:00 HKT), 13:30 IST | wiki chains; dora detail | PASS | Both pages agree (2026-12-11). |
| OR-14 | Demo Day: 15 Dec 06:00 UTC (14:00 HKT) | wiki chains; dora detail; qday.io | PASS | Dates agree (2026-12-15). |
| OR-15 | $1,500 USDT prizes; top 5 = $800/$500/$200 | qday.io + dora detail | PASS | Captured from organizer pages; eligibility (§19, OR-16). |
| OR-16 | Prizes subject to eligibility; deadlines firm | dora detail; qday.io/builder-challenge "Prizes are subject to eligibility checks" | UNKNOWN (India) / PASS (deadlines) | India prize eligibility UNKNOWN (§19). Deadlines firm (verified). |
| OR-17 | No tokens issued/promised by participant | dora eligibility + qday.io/builder-challenge | PASS | No tokens claimed; faucet usage planned (testnet) — tQDAY/tUSD8 only. |
| OR-18 | Force 2–4 members or solo | dora detail | PASS | Solo entry, AI-assisted (disclosed in NOTICE.md); solo allowed. |
| OR-19 | Fast track into mainnet builder program | qday.io/builder-challenge | N/A | Post-decision (Q1 2027 mainnet per wiki §1.5–1.6). |
| OR-20 | EVM-compatible toolchain (Foundry, viem...) | qday.io + wiki (1.4) | PASS | Foundry 1.5.1, viem 2.58.4 used as documented. |

## Newly surfaced notes

- OR-4 TESTNET DEPLOYMENT: NOT RUN (approval-gated, §24 — "Signing or broadcasting testnet transactions" requires explicit approval).
- OR-3 testnet settlement: NOT RUN. "Local demo ≠ testnet settlement" (docs/EXECUTION_BASELINE_20261123.md).
- OR-6 source hosting: the DoraHacks detail page says "Open Source Codebase: A public GitHub repository link" — official QDay English page says "public GitHub repository." GitHub blocked. GitLab/Codeberg path PREPARED but not confirmed — **this is an UNKNOWN, not an implicit pass** (§19).
- OR-12 submission: blocked on GitHub restriction + India eligibility unknown (§19).

## Requirement gaps (honest assessment, final answer)

- **Gap 1: Source hosting.** UNKNOWN — organizer must confirm GitLab/CodeBridge is acceptable, or the entry is blocked (§19).
- **Gap 2: India prize eligibility.** UNKNOWN — organizer must answer (§19).
- **Gap 3: Testnet deployment + settlement.** NOT RUN — approval-gated (§24); everything local is PASS.

## Notes

- Dates verified against both organizer pages (2026-12-11 08:00 UTC deadline, 2026-12-15 06:00 UTC demo day) — PASS.
- All other functional requirements are demonstrably met LOCALLY (or as far as local access allows).

## Timeline sanity

- As of 2026-12-10 (UTC): build window closes 2026-12-11 08:00 UTC (~1 day). Core development completed within the window.
- Demo Day: 2026-12-15 06:00 UTC — PASS vs organizer pages.
- India prize window: 2026-12-11 13:30 IST — UNKNOWN (OR-16).

Next steps for the operator: answer §19 gaps, approve deployment (§24), approve official submission (§25 Gate O/P).
