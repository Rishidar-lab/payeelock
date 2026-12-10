# PayeeLock — docs/JUDGING_SCORECARD.md — Judging Scorecard (Aevum Builder Challenge #1)

Judging weights (official, per prompt §1):
- Innovation/originality: 20
- User experience: 15
- Technical quality/integration: 15
- Real-world utility: 15
- Safety/trust/controls: 15
- Demo: 10
- Documentation: 10

Scorecard (to be filled after judging, if the operator/QDay share results):

| Criterion | Max | Self-assessment | Notes |
| --------- | --- | --------------- | ----- |
| Innovation/originality | 20 | — | Confirmation-of-Payee enforcement at settlement (docs/DESIGN_DECISIONS.md). |
| User experience | 15 | — | 4-screen React+Vite app (web/); mint screens/screens). |
| Technical quality/integration | 15 | — | Foundry 55/55 (docs/TEST_MATRIX.md); Aevum Testnet integration pending (approval). |
| Real-world utility | 15 | — | SME/freelancer invoices, agent-authorized bills (docs/THREAT_MODEL.md). |
| Safety/trust/controls | 15 | — | Escrow-free; router-holds-funds accounting (docs/THREAT_MODEL.md); honest limits (docs/KNOWN_LIMITATIONS.md). |
| Demo | 10 | — | Demo script (docs/DEMO_SCRIPT.md); agent demo (agent/); evidence (evidence/). |
| Documentation | 10 | — | docs/ARCHITECTURE.md, THREAT_MODEL.md, TRUST_ASSUMPTIONS.md, PAYMENT_PROTOCOL.md, DESIGN_DECISIONS.md, DEPLOYMENT.md, TEST_MATRIX.md, KNOWN_LIMITATIONS.md, DEMO_SCRIPT.md, ORGANIZER_INQUIRY.md, JUDGING_SCORECARD.md. |

## Notes for scorers

- Safety/trust: the strongest area — per-invoice payout binding + versioned
  rotations + agent grants with caps. Honest about limitations.
- Innovation: billed as "payee-signed, version-bound invoice authorization
  enforced during settlement" (C2 PayeeLock per Jen). The concept is novel vs.
  conventional wallet warnings.
- Demo: local mock-chain demos + real testnet settlement (approval-gated).

## Track of approval-gated items (§24)

- Testnet deployment + canary (TESTNET).
- Real tUSD8 settlement (TESTNET, §24 REQUIRES).
- Official submission (the submission checklist Gate O/P).

## Filled by

the operator + QDay judges after 2026-12-15 judging period (per organizer calendar).
