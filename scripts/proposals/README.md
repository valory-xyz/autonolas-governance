# Governance proposals

Index of on-chain governance proposals prepared for the Olas DAO.

Going forward, each proposal lives in its own `proposal_<N>/` subfolder containing:
- the calldata builder (Forge script) and/or JS builder,
- an annotated, self-contained **HTML** breakdown (selectors, encoded arguments and addresses decoded and labelled, with the copy-paste `propose()` arrays and the pre-computed `proposalId`),
- a `description.txt` (the exact on-chain proposal description),
- a `README.md` describing the proposal.

Every proposal description must contain the sentence:
> In accordance with Autonolas DAO Constitution at ipfs://bafybeibrhz6hnxsxcbv7dkzerq4chssotexb276pidzwclbytzj7m4t47u

L1 effects are validated by Forge fork tests under [`test/proposals/`](../../test/proposals). L2 (bridged)
effects are validated separately via Tenderly simulations on the destination chain — except where Tenderly
does not support the chain, as with Mode (34443), in which case a destination-chain Forge fork test stands in
(see [proposal_13](proposal_13/README.md#l2--destination-chain-validation)).

## Proposals

| # | Summary | Folder | Annotated HTML | Fork test (L1) |
|---|---------|--------|----------------|----------------|
| 11 | Olas Governance & GuardCM activation: migrate Timelock roles to the new GovernorOLAS, configure + swap in the new GuardCM, set new Celo BalanceTrackers, upgrade Tokenomics impl (post-audit resolutions) | [proposal_11/](proposal_11) | [proposal_11.html](proposal_11/proposal_11.html) | [Proposal11Activation.t.sol](../../test/proposals/Proposal11Activation.t.sol) |
| 12 | Un-nominate 20 legacy staking contract nominees from VoteWeighting (Pearl Beta Mech Marketplace I–VIII, Polymarket ×3, Optimus Alpha II–IV, Pett.AI ×2, Agents.fun ×3, one invalid-metadata contract); LST and the new staking generation stay nominated | [proposal_12/](proposal_12) | [proposal_12.html](proposal_12/proposal_12.html) | [Proposal12Unnominate.t.sol](../../test/proposals/Proposal12Unnominate.t.sol) |
| 13 | Cross-chain housekeeping: register the Mode bridge route in GuardCM; de-allowlist a superseded V1 staking implementation on Mode; retire the PolySafe creator on Polygon (closes registries #30) | [proposal_13/](proposal_13) | [proposal_13.html](proposal_13/proposal_13.html) | [Proposal13Housekeeping.t.sol](../../test/proposals/Proposal13Housekeeping.t.sol) |
| 16 | Adopt the Olas instance on Robinhood Chain (4663) as canonical: register its deposit processor with the Dispenser; register its bridge route in GuardCM; allowlist the same selector set the CM holds elsewhere (pause ×2, drain ×2 — not unpause). All three are direct L1 calls | [proposal_16/](proposal_16) | [proposal_16.html](proposal_16/proposal_16.html) | [Proposal16Robinhood.t.sol](../../test/proposals/Proposal16Robinhood.t.sol) |
| 21 | Staking maintenance across nine chains: remove one nominee, set the maximum staking incentive per nominee per epoch to 2000 OLAS, update the staking verifier limits, remove 156 staking contracts outside the current staking set | [proposal_21/](proposal_21) | [proposal_21.html](proposal_21/proposal_21.html) | [Proposal21ForkL1.t.sol](../../test/proposals/Proposal21ForkL1.t.sol) |

### Legacy proposals

Proposals 01–10 are the standalone scripts in this directory (`proposal_01_*.js` … `proposal_10_*.js`),
which print `targets / values / calldatas / description` for a single action each. They predate the
per-folder + annotated-HTML convention.
