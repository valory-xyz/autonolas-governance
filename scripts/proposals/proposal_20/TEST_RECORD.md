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

### Destination legs — NVM marketplace call executed as the mediator/owner
```
GNOSIS_RPC_URL / POLYGON_RPC_URL / OPTIMISM_RPC_URL / BASE_RPC_URL = <rpc>
forge test --match-contract Proposal20NvmLegs -vv
[PASS] test_gnosis()    marketplace 0x735FAAb1…  — 0x65fd74C2… : true → false
[PASS] test_polygon()   marketplace 0x343F2B00…  — 0x43fB32f2… : true → false
[PASS] test_optimism()  marketplace 0x46C0D07F…  — 0x02C26437… : true → false
[PASS] test_base()      marketplace 0xf24eE42e…  — 0x847bBE8b… and 0x7beD01f8… : true → false
```
Each leg forks the chain at latest, asserts the factory is enabled pre-exec, delivers the proposal's exact
inner `setMechFactoryStatuses(…, false)` calldata as the marketplace owner (the governance mediator), and
asserts it is disabled post-exec. The bridge wrapper is byte-identical to proposal 17's executed marketplace
legs.

### Destination legs — staking-verifier call executed as the mediator/owner
```
GNOSIS_RPC_URL / BASE_RPC_URL = <rpc>
forge test --match-contract Proposal20VerifierLegs -vv
[PASS] test_gnosis_verifier()  verifier 0x1D59DadE…404C  — 0x9fFC6B45…6701 : true → false ; implementationsCheck stays true
[PASS] test_base_verifier()    verifier 0x10c5525F…CAd4  — 0x64003846…182F : true → false ; implementationsCheck stays true
```
Each leg forks the chain at latest, asserts the legacy implementation is whitelisted and the check is enforced
pre-exec, delivers the proposal's exact inner `setImplementationsStatuses([impl], [false], true)` calldata as
the verifier owner (the governance mediator), and asserts post-exec the implementation is removed
(`mapImplementations` `true → false`) while `implementationsCheck` **remains `true`** — the whitelist stays
enforced (the trailing `setCheck=true`). The bridge wrapper is byte-identical to the NVM legs.
