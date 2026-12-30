# Proposal 21 — Staking parameters, verifier limits and staking factory maintenance

Maintenance of the Olas staking mechanism ([AIP-4](https://github.com/valory-xyz/autonolas-aip/blob/main/content/aips/aip-4/core-olas-staking.md)). Thirteen Governor actions across nine chains.

| # | Call | Effect |
|---|---|---|
| 0 | `VoteWeighting.removeNominee` (`0xe8748e2C…0730`) | Removes the nominee `0x98B92A0ef4967CBcD7cA6fffFF0A605dC48720A8` on Base (8453) |
| 1 | `Tokenomics.changeStakingParams(2000e18, 50)` (`0xc096362f…e300`) | Maximum staking incentive per nominee per epoch 60000 → **2000 OLAS**; minimum staking weight unchanged at 50 bps. Applies from the epoch after execution |
| 2–12 | `StakingVerifier.changeStakingLimits(5000e18, 2592000, 44, 0.101e18)` on nine chains | `minStakingDepositLimit` 10000 → **5000 OLAS**, `apyLimit` 3e18 → **0.101e18**; the other two limits are unchanged |
| 3–11 | `StakingFactory.removeInstance` on eight chains | Removes **156** staking contracts outside the current staking set |

**Pre-computed proposalId:** `0x2f956cbd2d740bb4b187563a5e225b54253d8113d333946f05b01cc806d881ec`
**descriptionHash:** `0xbc490f631ee2d89c7e0e59d8677b5564c4a4077db1dedd59981482f73a1b182f`
**Total ETH value:** `345000000000000` wei (0.000345 ETH, for the three Arbitrum and Robinhood tickets)

| Chain | Entries | Route | Removed | Kept |
|---|---|---|---|---|
| Ethereum | 2, 3 | direct | 1 | 0 |
| Gnosis | 4 | AMB → HomeMediator | 66 | 5 |
| Polygon | 5 | FxRoot → FxGovernorTunnel | 15 | 3 |
| Optimism | 6 | L1CrossDomainMessenger → OptimismMessenger | 8 | 3 |
| Base | 7 | L1CrossDomainMessenger → OptimismMessenger | 55 | 3 |
| Celo | 8 | L1CrossDomainMessenger → OptimismMessenger | 3 | 0 |
| Mode | 9 | L1CrossDomainMessenger → OptimismMessenger | 7 | 0 |
| Arbitrum | 10, 11 | retryable tickets | 1 | 0 |
| Robinhood | 12 | retryable ticket | 0 | 3 |

## Status — submitted on-chain

Submitted to GovernorOLAS `0x060D0CBdDFb0498d610E2EF55C01516B5B1251E6` on **2026-12-30 16:10:59 UTC**, tx [`0x1f5e7991…adbceb`](https://etherscan.io/tx/0x1f5e799164f67961f3db77ca631de8340fc4332b4942897bdcd3e49d19adbceb), block 26744224. The on-chain proposalId equals the one above. Voting runs from block 26757316 (about 1 January 2027, 12:10 UTC) to block 26776951 (about 4 January 2027, 06:05 UTC).

## Effect

- **Verifier limits** apply when a staking contract is created. They do not change contracts that already exist.
- **`removeInstance` is permanent.** A removed contract receives no further staking incentives; an amount addressed to it is withheld by the chain's target dispenser instead. OLAS it already holds stays there, and services staked in it can still be unstaked.
- **`removeNominee` is permanent.** The same contract cannot be nominated again.
- Of the 156 contracts, 102 were created by the protocol deployer `0xEB2A22b27C7Ad5eeE424Fd90b376c745E60f914E` and 54 by other accounts.
- None of these permissions is delegated to the community multisig: GuardCM has no allowlist entry for these calls on any of the nine chains, so nothing needs revoking.

## Execution

- **Fund the tickets.** `execute()` needs 0.000345 ETH: send it with the call or fund the Timelock first. Execute while the L1 base fee is at or below 50 gwei.
- **Timing.** `VoteWeighting` does not allow a nominee to be removed in the last week before the epoch can close, so execute before **2027-01-06 08:26:35 UTC**.
- `propose()` and `execute()` each use about 11.6M gas, within the 16.78M per-transaction cap.

## Reproduce & verify

```bash
# 1) Build: prints the entries, descriptionHash and proposalId
forge script scripts/proposals/proposal_21/Proposal21.s.sol:Proposal21 --sig "run()"

# 2) Committed artifacts equal the builder output (no RPC)
forge test --match-contract Proposal21Artifacts -vv

# 3) The decoded HTML regenerates byte-identically
node scripts/proposals/proposal_21/annotate.js "Proposal 21 — staking parameters and factory maintenance"
git diff --exit-code scripts/proposals/proposal_21/proposal_21.html

# 4) Fork tests
ETH_RPC_URL=<rpc> forge test --match-contract "Proposal21ForkL1|Proposal21GovernorE2E" -vv
forge test --match-contract Proposal21L2Legs -vv   # public RPC defaults, override with <CHAIN>_RPC_URL
```

Results are in [TEST_RECORD.md](TEST_RECORD.md).

## Current staking set (stays enabled)

| Chain | Contract | Name |
|---|---|---|
| Gnosis | `0x9C254A169D71cFF6766D9702425Ec467B62B95EC` | Omenstrat VIII |
| Gnosis | `0x36CB5b4e6befc5Cc3f6801Cc290C3d9148f6D7Cf` | Omenstrat IX |
| Gnosis | `0xd467492f65FCA11786982b9743ed4E1F79cE81A1` | Omenstrat X |
| Gnosis | `0xe09B0b884A0d483f52BE854CdaaA59e0150bF9c2` | Connect I |
| Gnosis | `0xC6860D6127fa605403f1567513D9c6ebfB8A278A` | Connect II |
| Polygon | `0x003685C1F4B978e4D975D2457f707e8d6Eedc62E` | Polystrat VIII |
| Polygon | `0x1eFb70d9e7ec63F7CC51BF684E3e4AF54eF3CE46` | Polystrat VII |
| Polygon | `0x1674997dA73Bfb3116aC251fF9E1dB2905D18223` | Polystrat IX |
| Optimism | `0x767F4101183Ca56325270facbF0FcdDFEfd043aA` | Optimus V |
| Optimism | `0x307a23a821f7B837308cfd7673650674B5780b36` | Optimus VI |
| Optimism | `0xaDa8AFB446576483B791f58Da33b20ebd217c1fE` | Optimus IV |
| Base | `0x180E4A9A59BA5B6817fA0668A864343147E8A63b` | Basius IV |
| Base | `0xad7f7DE6909f1DE49c14F4003d37485A02012159` | Basius V |
| Base | `0x3639E1C2F9a7FF11aAdD239Cd778A7b5af39820b` | Basius VI |
| Robinhood | `0x228DC61b838D6eD82347a93aA2cd3e28544808Ea` | Connect I |
| Robinhood | `0x009Cda4D71c56Db6A1bac850483DB8E01D32884E` | Connect II |
| Robinhood | `0x7Bb72fa48b274672Cb6A362045cdCf470aEe99b2` | Connect III |

## Staking contracts removed

Names are the on-chain metadata names.

<details><summary>Ethereum (1)</summary>

| Contract | Name |
|---|---|
| `0x5A40e2661b3eE672e945445f885f975a51a6C461` | MarketPlace Supply Alpha |

</details>

<details><summary>Gnosis (66)</summary>

| Contract | Name |
|---|---|
| `0xeF44Fb0842DDeF59D37f85D61A1eF492bbA6135d` | Pearl Beta |
| `0x389B46c259631Acd6a69Bde8B6cEe218230bAE8C` | Quickstart Beta - Hobbyist |
| `0x5344B7DD311e5d3DdDd46A4f71481bD7b05AAA3e` | Quickstart Beta - Expert |
| `0xb964e44c126410df341ae04B13aB10A985fE3513` | Quickstart Beta - Expert 2 |
| `0x80faD33Cadb5F53f9D29F02Db97D682E8b101618` | Quickstart Beta - Expert 3 |
| `0x1c2F82413666d2a3fD8bC337b0268e62dDF67434` | Pearl Beta 2 |
| `0x238EB6993b90a978ec6AAD7530d6429c949C08DA` | Quickstart Beta - Hobbyist 2 |
| `0xDaF34eC46298b53a3d24CBCb431E84eBd23927dA` | Pearl Beta - Mech Marketplace |
| `0x998dEFafD094817EF329f6dc79c703f1CF18bC90` | Mech Service - Mech Marketplace |
| `0xaD9d891134443B443D7F30013c7e14Fe27F2E029` | Quickstart Beta - Expert 4 |
| `0xE56dF1E563De1B10715cB313D514af350D207212` | Quickstart Beta - Expert 5 |
| `0xBd59Ff0522aA773cB6074ce83cD1e4a05A457bc1` | Pearl Beta 3 |
| `0x3052451e1eAee78e62E169AfdF6288F8791F2918` | Pearl Beta 4 |
| `0x4Abe376Fda28c2F43b84884E5f822eA775DeA9F4` | Pearl Beta 5 |
| `0x2546214aEE7eEa4bEE7689C81231017CA231Dc93` | Quickstart Beta - Expert 6 |
| `0xD7A3C8b975f71030135f1a66e9e23164d54fF455` | Quickstart Beta - Expert 7 |
| `0x356C108D49C5eebd21c84c04E9162de41933030c` | Quickstart Beta - Expert 8 |
| `0x17dBAe44BC5618Cc254055b386A29576b4F87015` | Quickstart Beta - Expert 9 |
| `0xB0ef657b8302bd2c74B6E6D9B2b4b39145b19c6f` | Quickstart Beta - Expert 10 |
| `0x3112c1613eAC3dBAE3D4E38CeF023eb9E2C91CF7` | Quickstart Beta - Expert 11 |
| `0xF4a75F476801B3fBB2e7093aCDcc3576593Cc1fc` | Quickstart Beta - Expert 12 |
| `0x88eB38FF79fBa8C19943C0e5Acfa67D5876AdCC1` | Quickstart Beta - Expert 15 |
| `0x6c65430515c70a3f5E62107CC301685B7D46f991` | Quickstart Beta - Expert 16 |
| `0x6C6D01e8eA8f806eF0c22F0ef7ed81D868C1aB39` | Pearl Beta 6 |
| `0x1430107A785C3A36a0C1FC0ee09B9631e2E72aFf` | Quickstart Beta - Expert 17 |
| `0x041e679d04Fc0D4f75Eb937Dea729Df09a58e454` | Quickstart Beta - Expert 18 |
| `0x9d6e7aB0B5B48aE5c146936147C639fEf4575231` | MarketPlace Demand Alpha 1 |
| `0x9fb17E549FefcCA630dd92Ea143703CeE4Ea4340` | MarketPlace Demand Alpha 2 |
| `0xCAbD0C941E54147D40644CF7DA7e36d70DF46f44` | MarketPlace Supply Alpha |
| `0xAb10188207Ea030555f53C8A84339A92f473aa5e` | Pearl Beta Mech Marketplace |
| `0x8d7bE092d154b01d404f1aCCFA22Cef98C613B5D` | Pearl Beta Mech Marketplace II |
| `0xdB9E2713c3dA3C403F2eA6E570eB978b00304e9E` | Quickstart Beta Mech MarketPlace - Expert 1 |
| `0x1E90522b45c771DCF5f79645B9e96551d2ECaF62` | Quickstart Beta Mech MarketPlace - Expert 2 |
| `0x9D00A0551F20979080d3762005C9B74D7Aa77b85` | Pearl Beta Mech Marketplace III |
| `0xE2f80659dB1069f3B6a08af1A62064190c119543` | Pearl Beta Mech MarketPlace IV |
| `0x75EECA6207be98cAc3fDE8a20eCd7B01e50b3472` | Quickstart Beta Mech MarketPlace - Expert 3 |
| `0x9c7F6103e3a72E4d1805b9C683Ea5B370Ec1a99f` | Quickstart Beta Mech MarketPlace - Expert 4 |
| `0xcdC603e0Ee55Aae92519f9770f214b2Be4967f7d` | Quickstart Beta Mech MarketPlace - Expert 5 |
| `0x22D6cd3d587D8391C3aAE83a783f26c67ab54A85` | Quickstart Beta Mech MarketPlace - Expert 6 |
| `0xaaEcdf4d0CBd6Ca0622892Ac6044472f3912A5f3` | Quickstart Beta Mech MarketPlace - Expert 7 |
| `0x168aED532a0CD8868c22Fc77937Af78b363652B1` | Quickstart Beta Mech MarketPlace - Expert 8 |
| `0x705ad5d375c8512084Abf505a4e2bde65e8cd82f` | OneSoul Staking |
| `0xE23f0358F7062bfc5E3Ca8F677D5D6D530672F9e` | OneSoul Staking test1 |
| `0xe962DD85866F41F008bA5edf0F92583460E4F935` | Supafund Agent test |
| `0x0a0a94b09438b34d9281683161782DE66a681a63` | Supafund Agent |
| `0x2540Ea7b11a557957a913E7Ef314A9aF28472c08` | Supafund Agent test 2 |
| `0x2da9Ae6F0C5E9BA561c1f92f265BbE80D753A538` | (no metadata name) |
| `0xdDa9cD214F12e7C2D58E871404A0A3B1177065C8` | Quickstart Beta Mech MarketPlace - Expert 9 |
| `0x53a38655B4e659eF4C7F88A26fbF5c67932C7156` | Quickstart Beta Mech MarketPlace - Expert 10 |
| `0x8f45b95d5BF34E05F753B25df1fdf84625F8C674` | LST Beta |
| `0x22FA631064A99c43196ec5f8324b73211Ced98f9` | LST |
| `0x1eaDe40561C61fa7AcC5D816b1FC55a8d9B58519` | Quickstart Beta Mech MarketPlace - Expert 11 |
| `0x99Fe6B5C9980Fc3A44b1Dc32A76Db6aDfcf4c75e` | Quickstart Beta Mech MarketPlace - Expert 12 |
| `0x7D9CAB87F8A805d4882D07aAc3fC875224EC9885` | Mech Service - Mech Marketplace |
| `0x1F81cF353051dAA8919d1777c58b667025794dDc` | Quickstart Beta Mech MarketPlace - Expert 13 |
| `0x536D04dBD9A2310152a0D2d8D18daDFCA8Bb26b0` | Pearl Beta Mech Marketplace V |
| `0xac3Ed39D18d9C951BD2e7F0024114849C0a25295` | Pearl Beta Mech Marketplace VI |
| `0xB2303F9913f11131A74F4b05099Ced2043cc72C4` | Pearl Beta Mech Marketplace VII |
| `0x12bdd401Ac300482f4017C64c6c930ee40424c08` | Pearl Beta Mech Marketplace VIII |
| `0x1E215da0541B4a77a66e21F17413A877B84Ab129` | Omenstrat I |
| `0xC2BbfC0d2F5a341DcdCc9f3B78FAF7B04f0244ff` | Omenstrat II |
| `0xABD4f159a088E7f18FEE8241cF9367f1d746780f` | Omenstrat III |
| `0xc9940B9dACA9FDf1B0cD6dE8e3D25ddDC8C9fd0D` | Omenstrat IV |
| `0x93aAA7155942700cad74c250263fB2D0c6F72B27` | Omenstrat V |
| `0xB7ab6F7e6993Df1f0c6A9B177B169Faf4b0C9CCa` | Omenstrat VI |
| `0xB801FD1728Eef27418FE03720b1FF3E769F35152` | Omenstrat VII |

</details>

<details><summary>Polygon (15)</summary>

| Contract | Name |
|---|---|
| `0x22D58680F643333F93205B956a4Aa1dC203a16Ad` | Polymarket Beta - II |
| `0xf7F371f2E72E326d42323562a14ED01fF5a53D12` | Polystrat VI |
| `0x8887C2852986e7cbaC99B6065fFe53074A6BCC26` | Polymarket Alpha - III |
| `0x12b7a041531f7011De8f96bbc6cEBBAA86545516` | Polystrat I |
| `0x7dbF10769CA7528ec9aA440b668C716Caf08e7EA` | Polystrat III |
| `0x9F1936f6afB5EAaA2220032Cf5e265F2Cc9511Cc` | Polymarket Beta - I |
| `0xa7FB35ec6f04994C156254e7c30F3f31Fad2E9f8` | Polymarket Alpha - I |
| `0x25a13AC34D77c46d9DFCCA59AF11377569867414` | Polymarket Alpha - I |
| `0x35C9C87a8caD9B7fd9d367Eb4Fd287365688E000` | Polystrat I |
| `0x2DAF68266730875C37360bAbF4bAF5B6cb9d84c1` | Polymarket Alpha - II |
| `0xb7D3Bad3a08889838096b4B583fA6785c614d0a5` | Polystrat IV |
| `0xD7F69649691039E86F15153c7BD567aA0049d122` | Polystrat II |
| `0x3aE11E2dd9a055af3dA61Ae2e36515D1612d7D93` | MarketPlace Supply Alpha |
| `0xBC8B915d05163935460eA9c334B0606d9652211f` | Polymarket Alpha - III |
| `0x4c367f1Df1e16263d55A896c0909cCa7333D835F` | Polystrat V |

</details>

<details><summary>Optimism (8)</summary>

| Contract | Name |
|---|---|
| `0xCDA7deEf16f6b1BfC1bB5C89B7E4FAa91D9ebF7b` | Optimus I |
| `0xBB375C8d8517e6956AF7044Fe676F2100505624f` | MarketPlace Supply Alpha |
| `0x6891Cf116f9a3bDbD1e89413118eF81F69D298C3` | Optimus Alpha IV |
| `0x0f69f35652B1acdbD769049334f1AC580927E139` | Optimus Alpha III |
| `0x746281b8fbDbd008729Dc9382392810F771B1BfD` | Optimus II |
| `0xBCA056952D2A7a8dD4A002079219807CFDF9fd29` | Optimus Alpha II |
| `0x5a4317A5695aD6E86744eFC824414cF899f07C68` | Optimus III |
| `0x88996bbdE7f982D93214881756840cE2c77C4992` | Optimus Alpha |

</details>

<details><summary>Base (55)</summary>

| Contract | Name |
|---|---|
| `0x8976ab7Da0658293aE04af69D344dCA0f5EA6D61` | Contribute Alpha |
| `0x95146Adf659f455f300D7521B3b62A3b6c4aBA1F` | Contribute Alpha |
| `0x2C8a5aC7B431ce04a037747519BA475884BCe2Fb` | Contribute Alpha 2 |
| `0x708E511d5fcB3bd5a5d42F42aA9a69EC5B0Ee2E8` | Contribute Alpha 3 |
| `0x06702A05312091013FdB50C8b60B98ca30762931` | MemeBase Alpha |
| `0xc653622FD75026a020995a1d8c8651316cBBc4dA` | MemeBase Alpha II |
| `0x6011E09e7c095e76980b22498d69dF18EB62BeD8` | MemeBase Beta I |
| `0xfb7669c3AdF673b3A545Fa5acd987dbfdA805e22` | MemeBase Beta II |
| `0xCA61633b03c54F64b6A7F1f9A9C0A6Feb231Cc4D` | MemeBase Beta III |
| `0xe2E68dDafbdC0Ae48E39cDd1E778298e9d865cF4` | Contribute Beta I |
| `0x6Ce93E724606c365Fc882D4D6dfb4A0a35fE2387` | Contribute Beta II |
| `0x28877FFc6583170a4C9eD0121fc3195d06fd3A26` | Contribute Beta III |
| `0x38Eb3838Dab06932E7E1E965c6F922aDfE494b88` | MarketPlace Demand Alpha 1 |
| `0xBE6E12364B549622395999dB0dB53f163994D7AF` | MarketPlace Demand Alpha 2 |
| `0xB14Cd66c6c601230EA79fa7Cc072E5E0C2F3A756` | MarketPlace Supply Alpha |
| `0x2585e63df7BD9De8e058884D496658a030b5c6ce` | Agents.fun 1 |
| `0x26FA75ef9Ccaa60E58260226A71e9d07564C01bF` | Agents.fun 2 |
| `0x4D4233EBF0473Ca8f34d105A6256A2389176F0Ce` | Agents.fun 3 |
| `0x9f6198B77bc1DE493a00a8107878114fe427d593` | Onesoul test1 |
| `0x57cBcC560304c40f63E4Fb795B92D472B8Efcc5C` | Onesoul test1 |
| `0x9cb8cf78144Ed6aB415334bFeb9dfEE9B9b9E9B1` | OneSoul test |
| `0x3df71a3D147395025B0aBBcD85eD13c2b09374c7` | test 1 soul |
| `0xcd5a55E23d9b5596E180178CAc2da3fdE6679211` | Test1 |
| `0x44d5c0147568fF035838B217b1c2102A0CC2b923` | Mindshare TESTING |
| `0x3f281B8Dc48B4D6618ae8fa8A4E4305FB049AA2e` | Olas Test |
| `0x7be03968b8764348d02AAeFEA0cDEcd29344bc0D` | OneSoul Dating Agent Staking |
| `0x5FA85b4CC19D9C25c6a35847F5824C4991c6E854` | QuorumAgentStaker |
| `0x69f979e61095353cE96d9B257F7AD18B8922a4a8` | QuorumAgentStakerv2 |
| `0x2C402f9CeC38e1f996949295fceAD0c30CEb6622` | QuorumAgentStakerv3 |
| `0x8b8a86A056D3145Ec2ecc30FB52C3aF2e6daB7C5` | Mindshare TESTING |
| `0xeF662b5266db0AeFe55554c50cA6Ad25c1DA16fb` | QuorumAgentStakerv4 |
| `0xC29D2594dbf14e884Bd9694F26C528CD31aB8fd4` | QuorumAgentStakerv5 |
| `0x93Ec3beEb1CCd86e32F7C1473A3ED2F1542d622c` | Pett.AI Agent Staking Contract |
| `0x3d4C723c6a93b2e463a4ea0a6b4e74a55E556B43` | QuorumAgentStakerv6 |
| `0xd5EB32932e002b5FA19cD86ED61655a733B1eCe8` | Pett.AI Agent Staking Contract |
| `0x9C36f1E1Bb182e1BFDA961b7051CdD8e00bFE046` | OneSoul Dating Agent Staking |
| `0x31183503be52391844594b4B587F0e764eB3956E` | Pett.AI Agent Staking Contract |
| `0xa0681D824492F9070B7cEFf58fE0ffD189E3e0dE` | OneSoul Dating Agent Staking |
| `0x637D52d57DF450DD11C850F0e985a4C7c226E12a` | OneSoul Dating Agent Staking |
| `0xb93607d2173f847a18567809dB51345d4EA38bAd` | Agents.fun 4 |
| `0xEA15F76D7316B09b3f89613e32d3B780619d61e2` | Pett.AI Agent Staking Contract 2 |
| `0xFA0ca3935758cB81D35A8F1395b9Eb5a596ce301` | Pett.AI Agent Staking Contract |
| `0x00D544c10BDC0E9b0a71CeAF52C1342BB8f21c1D` | Pett.AI Agent Staking Contract 2 |
| `0xB55bD525d0d2316A3050E13fC3582d25D0F2ac07` | (no metadata name) |
| `0xe12c5D5499dB78DD4467a951F1a96eCcD50FAc59` | (no metadata name) |
| `0xDaF824D33270DE8C74Ed15Af6C0e8b0809db80c4` | (no metadata name) |
| `0x0dfaFbf570e9E813507aAE18aA08dFbA0aBc5139` | (no metadata name) |
| `0x4D804a665097855b1158CD8045A819ee9fD0e540` | OneSoul Dating Agent Staking |
| `0xc279Cf9Fc8DD0c4A58227ef1189cbb3f0f575F40` | OneSoul Dating Agent Staking |
| `0x66A92CDa5B319DCCcAC6c1cECbb690CA3Fb59488` | (no metadata name) |
| `0x51c5f4982B9b0B3c0482678f5847EA6228Cc8E54` | (no metadata name) |
| `0x0fB55CEf7B12B76ea52900325461a5443F51B43F` | Basius I |
| `0x728ca3b024Ba4c273695Df6e45e79DB675B8c756` | Basius II |
| `0x9593C4524DF86f46935aa0eC996B4ccBe71c8234` | Basius III |
| `0x98B92A0ef4967CBcD7cA6fffFF0A605dC48720A8` | (no metadata name) |

</details>

<details><summary>Celo (3)</summary>

| Contract | Name |
|---|---|
| `0xf39cd0eE4C502Df7D26F28cFAdd579724A3CFCe8` | MemeCelo Alpha |
| `0x6cc3A0d25E2AC7D8fF119Ef92d5523259C6DC821` | MarketPlace Supply Alpha |
| `0x95D12D193d466237Bc1E92a1a7756e4264f574AB` | MemeCelo Alpha II |

</details>

<details><summary>Mode (7)</summary>

| Contract | Name |
|---|---|
| `0x5fc25f50E96857373C64dC0eDb1AbCBEd4587e91` | Optimus Alpha |
| `0x534C0A05B6d4d28d5f3630D6D74857B253cf8332` | Modius Alpha |
| `0xeC013E68FE4B5734643499887941eC197fd757D0` | Modius Alpha II |
| `0x9034D0413D122015710f1744A19eFb1d7c2CEB13` | Modius Alpha III |
| `0x8BcAdb2c291C159F9385964e5eD95a9887302862` | Modius Alpha IV |
| `0xA008F200a4EBa119d25a19C8E100751A6da1f52C` | Modius Alpha V |
| `0xeD8CDed731b34c90BDaf5F6e9d9035433cF73689` | Modius Alpha VI |

</details>

<details><summary>Arbitrum (1)</summary>

| Contract | Name |
|---|---|
| `0x646EcBE31DF12D17a949d65764187408f6bb095d` | MarketPlace Supply Alpha |

</details>
