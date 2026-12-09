# Proposal 20 — validation record

Run 2026-12-08 (rebuilt to add the legacy StakingToken implementation retirement on the Gnosis/Base
staking verifiers as entries 7–8, on top of the 2026-12-03 Nevermined mech-factory retirement as entries
3–6). `forge 1.5.1`, solc 0.8.30 (profile default). The CI workflow excludes `test/proposals/*`, so these
focused results are retained here with the proposal artifacts.

## Identity (4-way agreement)

| Source | proposalId | descriptionHash |
|---|---|---|
| Forge builder `Proposal20.run()` | `0x4e077e4b38e1896e9149d343b901d4296871b222499116bd9932b5940e6228b4` | `0x5d0100d029f70b7cc22f3cc4755a62b6aeb2c29acdea95e5527b437a2ef1d905` |
| `annotate.js` (decodes `calldata.json`, ethers) | same | same |
| `Proposal20Artifacts` (recomputed from committed artifacts) | same | same |
| committed `README.md` / `proposal_20.html` | same | same |

`total ETH value = 0 wei`, **9 entries** (3 direct L1 + 4 bridged NVM retirement + 2 bridged verifier retirement).
proposalId (uint): `35293641766974191440105804334925154234653966415306087490562777937022564837556`.

## Automated artifact check (no RPC)

```
forge test --match-contract Proposal20Artifacts -vv
[PASS] test_artifacts_match_builder()  — calldata.json + description.txt == builder (9 entries);
                                          proposalId/descHash == committed
```

HTML regeneration is byte-identical to the committed file:
```
node scripts/proposals/proposal_20/annotate.js "Proposal 20 — protocol maintenance"
git diff --exit-code scripts/proposals/proposal_20/proposal_20.html   # clean
```

## Fork tests

### L1 — all nine entries as the Timelock
```
ETH_RPC_URL=<rpc> forge test --match-contract Proposal20ForkL1 -vv   # ETH_FORK_BLOCK=26500400
[PASS] test_execute_L1()
  pre:  Tokenomics.dispenser()=0x5650300f… ; Treasury.dispenser()=0x5650300f… ; proxy.paused()=2
  post: Tokenomics.dispenser()=0x78Bd94F4… ; Treasury.dispenser()=0x78Bd94F4… ; proxy.paused()=0
  old Dispenser withdrawToAccount(): reverts (no longer the Treasury manager)
  entries 3–8 (AMB / FxRoot / OP-stack bridge dispatches): execute without revert
```
Block pinned in the test (`ETH_FORK_BLOCK=26500400`; override via env). The two added dispatches (entries
7–8) reuse the identical L1 entrypoints as entries 3 and 6 (AMB foreign bridge `0x4C36d291…`, Base
L1CrossDomainMessenger `0x866E82a6…`).

### Destination legs — NVM marketplace retirement delivered through the bridge
```
GNOSIS_RPC_URL / POLYGON_RPC_URL / OPTIMISM_RPC_URL / BASE_RPC_URL = <rpc>   (public RPC defaults)
forge test --match-contract Proposal20NvmLegs -vv
[PASS] test_gnosis()    mkt 0x735FAAb1…  — 0x65fd74C2… : true → false                 (fork block 49,696,144; L2 gas 78,992)
[PASS] test_polygon()   mkt 0x343F2B00…  — 0x43fB32f2… : true → false                 (fork block 98,730,509; L2 gas 78,985)
[PASS] test_optimism()  mkt 0x46C0D07F…  — 0x02C26437… : true → false                 (fork block 160,601,246; L2 gas 66,567)
[PASS] test_base()      mkt 0xf24eE42e…  — 0x847bBE8b… & 0x7beD01f8… : true → false    (fork block 68,054,469; L2 gas 88,020)
```
Each leg forks the chain and reproduces the REAL bridge delivery (shared `Proposal20LegBase`): it decodes the
proposal's own L1 entry (`buildProposal()[3..6]`, byte-identical to `calldata.json`), then invokes the
governance mediator's bridge entrypoint — `processMessageFromForeign` (Gnosis AMB), `processMessageFromSource`
(OP-stack) or `processMessageFromRoot` (Polygon FxGovernorTunnel) — AS the chain's relayer (AMB /
L2CrossDomainMessenger / FxChild) with the cross-domain sender spoofed to the L1 Timelock. It asserts
`marketplace.owner() == mediator` (so a mis-set owner fails the test rather than passing here and reverting on
delivery), that the L2 gas consumed fits the 2,000,000 bridged limit, and that every targeted factory flips
`true → false`. Forks at latest against a public RPC by default, so a missing RPC fails loudly instead of
reading as a pass. The bridge wrapper is byte-identical to proposal 17's executed marketplace legs.

### Destination legs — staking-verifier retirement delivered through the bridge
```
GNOSIS_RPC_URL / BASE_RPC_URL = <rpc>   (public RPC defaults)
forge test --match-contract Proposal20VerifierLegs -vv
[PASS] test_gnosis_verifier()  verifier 0x1D59DadE…404C — 0x9fFC6B45…6701 : true → false ; implementationsCheck stays true   (fork block 49,687,930; L2 gas 89,828)
[PASS] test_base_verifier()    verifier 0x10c5525F…CAd4 — 0x64003846…182F : true → false ; implementationsCheck stays true   (fork block 67,844,545; L2 gas 75,387)
```
Same real-bridge delivery as the NVM legs: decode `buildProposal()[7..8]`, deliver through the mediator as the
relayer (sender spoofed to the Timelock), assert `verifier.owner() == mediator` and the 2M bridged-gas fit,
then assert the legacy implementation is removed (`mapImplementations` `true → false`) while
`implementationsCheck` **remains `true`** (the trailing `setCheck=true` keeps the whitelist enforced). Removing
an implementation only affects validation of NEW staking-instance deployments; already-deployed instances are
unaffected. The measured L2 gas (≈90k Gnosis / ≈75k Base) matches the reviewer's independent simulation.

## Review follow-ups (2026-12-09)

Applied after @mariapiamo's review:
1. **Bridged delivery, not a direct owner prank.** Both destination suites now deliver the proposal's own
   bytes through the mediator entrypoint as the bridge relayer (sender spoofed to the Timelock) and assert
   `owner() == mediator` + the bridged-gas fit — so a wrong owner can no longer pass the test and fail on
   delivery. Shared helper: `test/proposals/Proposal20LegBase.sol`.
2. **Pinned blocks recorded.** The fork block and measured L2 gas of each PASS are recorded above.
3. **No silent skip.** The leg suites fork at latest against public-RPC defaults (overridable per chain), so a
   missing RPC fails loudly instead of logging `SKIP` and reporting PASS.
4. **README regeneration title fixed** to `"Proposal 20 — protocol maintenance"`, so `annotate.js` regenerates
   `proposal_20.html` byte-identically (verified `git diff --exit-code` clean). Proposal identity is
   unchanged: `proposalId 0x4e077e4b…`, `descriptionHash 0x5d0100d0…`.
