# Proposal 20 — validation record

Run 2026-12-03 (rebuilt to add the Nevermined mech-factory retirement as entries 3–6). `forge 1.5.1`,
solc 0.8.30 (profile default). The CI workflow excludes `test/proposals/*`, so these focused results are
retained here with the proposal artifacts.

## Identity (4-way agreement)

| Source | proposalId | descriptionHash |
|---|---|---|
| Forge builder `Proposal20.run()` | `0xf2629c35eb59faadfd48fcba22f2216a4dbc8f80afaf4a7dd36b43ab7cbf87b0` | `0xb7cc3671784ce0f983f12f2347c5b52d63f1bdaafc53cd99109e1ad7fd23bf03` |
| `annotate.js` (decodes `calldata.json`, ethers) | same | same |
| `Proposal20Artifacts` (recomputed from committed artifacts) | same | same |
| committed `README.md` / `proposal_20.html` | same | same |

`total ETH value = 0 wei`, **7 entries** (3 direct L1 + 4 bridged NVM retirement).
proposalId (uint): `109633938495591424182749892274069202949874446510078326185397015481887401936816`.

## Automated artifact check (no RPC)

```
forge test --match-contract Proposal20Artifacts -vv
[PASS] test_artifacts_match_builder()  — calldata.json + description.txt == builder (7 entries);
                                          proposalId/descHash == committed
```

HTML regeneration is byte-identical to the committed file:
```
node scripts/proposals/proposal_20/annotate.js "Proposal 20 — Dispenser cutover + Nevermined mech-factory retirement"
git diff --exit-code scripts/proposals/proposal_20/proposal_20.html   # clean
```

## Fork tests

### L1 — all seven entries as the Timelock
```
ETH_RPC_URL=<rpc> forge test --match-contract Proposal20ForkL1 -vv
[PASS] test_execute_L1()
  pre:  Tokenomics.dispenser()=0x5650300f… ; Treasury.dispenser()=0x5650300f… ; proxy.paused()=2
  post: Tokenomics.dispenser()=0x78Bd94F4… ; Treasury.dispenser()=0x78Bd94F4… ; proxy.paused()=0
  old Dispenser withdrawToAccount(): reverts (no longer the Treasury manager)
  entries 3–6 (AMB / FxRoot / OP-stack bridge dispatches): execute without revert
```
Block pinned in the test (`ETH_FORK_BLOCK=26500400`; override via env).

### Destination legs — inner marketplace call executed as the mediator/owner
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
