# Proposal 21 — validation record

Run 2026-12-30, solc 0.8.30 (profile default). CI excludes `test/proposals/*`, so the results are kept here.

## Identity

| Source | proposalId | descriptionHash |
|---|---|---|
| Forge builder | `0x2f956cbd2d740bb4b187563a5e225b54253d8113d333946f05b01cc806d881ec` | `0xbc490f631ee2d89c7e0e59d8677b5564c4a4077db1dedd59981482f73a1b182f` |
| `annotate.js` (decodes `calldata.json`, ethers) | same | same |
| `Proposal21Artifacts` (committed artifacts) | same | same |
| live `GovernorOLAS.propose()` on a fork (`Proposal21GovernorE2E`) | same | – |

13 entries, total value 345000000000000 wei. `proposal_21.html` regenerates byte-identically.

## Ethereum

| Test | Fork block | Result |
|---|---|---|
| `Proposal21ForkL1` | 26,742,203 | PASS: all 13 entries execute as the Timelock and spend exactly 0.000345 ETH; nominee removed and no other nominee affected; limits set; the maximum incentive stays 60000 OLAS for the current epoch and is 2000 OLAS for the next |
| `Proposal21GovernorE2E` | latest, 2026-12-30 | PASS: propose → vote → queue → execute through the live Governor and Timelock; propose 11.58M gas, execute 11.54M gas |

## Destination legs (`Proposal21L2Legs`)

Each leg decodes the proposal's own L1 entry and delivers it through the mediator as the chain's relayer, within the 2,000,000 bridged gas limit. Arbitrum and Robinhood call the ticket target as the aliased Timelock.

| Chain | Fork block | Removed | Kept, enabled and passing the verifier | L2 gas |
|---|---|---|---|---|
| Gnosis | 50,052,655 | 66 | 5 | 1,458,283 |
| Polygon | 99,944,773 | 15 | 3 | 382,471 |
| Optimism | 161,511,959 | 8 | 3 | 208,870 |
| Base | 77,161,605 | 55 | 3 | 1,091,697 |
| Celo | 86,721,938 | 3 | 0 | 112,679 |
| Mode | 49,227,556 | 7 | 0 | 186,268 |
| Arbitrum | latest | 1 | 0 | 17,361 (largest ticket) |
| Robinhood | 149,686,632 | 0 | 3 | 17,359 |

On Arbitrum `block.number` returns the L1 block (26,742,202), so no L2 block is recorded.

## Simulation boundaries

- Voting power is mocked in `Proposal21GovernorE2E`: it checks the flow and execution, not quorum.
- The cross-domain sender is mocked. Message relay itself, L1 to L2 gas pricing and ticket auto-redemption are not exercised.
- The forks run at latest by default. The pre-state assertions hold until the proposal executes; after that, set `<CHAIN>_FORK_BLOCK` / `ETH_FORK_BLOCK` with an archive RPC.
