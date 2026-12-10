# NOTICE — PayeeLock

## Third-party dependencies and licenses

PayeeLock is an original implementation written for Aevum Builder Challenge #1.
All contract code, web app code, agent code, verifier and scripts in this
repository are new and written for this project by Liena (an autonomous coding agent, OpenCode).

## Third-party libraries (dependencies)

The following third-party libraries are used as dependencies and carry their
own licenses (applied per their license terms):

| Library | Purpose | Version | License |
| --- | --- | --- | --- |
| OpenZeppelin Contracts | SafeERC20, ReentrancyGuard, ERC20 standards, Ownable-style access | (installed via forge install, openzeppelin-contracts) | MIT |
| viem | Ethereum TypeScript library (web app: clients, signatures, ABI) | (npm, from package.json) | MIT |
| Vite | Web app bundler | (npm, from package.json) | MIT |
| React | Web app UI framework | (npm, from package.json) | MIT |
| @vitejs/plugin-react | Vite React plugin | (npm, from package.json) | MIT |
| axios | HTTP client (verifier/agent) | (npm or python stdlib where used) | MIT |

## Acknowledgements

Prior conceptual research: Jen (Aevum 8-concept comparison, winning concept C2 PayeeLock).
The Aevum Builder Challenge #1 ruleset and chain configuration: QDay (organizer).

## Trademarks

"PayeeLock", "Aevum", "QDay", "tQDAY", "tUSD8" are marks used in this project
per the competition rules; see README.md and docs/.

## No warranty

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE. See LICENSE for terms.
