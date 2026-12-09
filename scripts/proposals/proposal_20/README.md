# Proposal 20 — Dispenser cutover + Nevermined mech-factory retirement + legacy StakingToken retirement

Nine Governor actions, all **value 0** (no prefund required). Entries 0–2 are direct Ethereum Timelock calls (the staking-incentive Dispenser cutover); entries 3–6 are bridged to each chain's governance mediator (retire the Nevermined subscription mech factories); entries 7–8 are bridged to the Gnosis and Base mediators (retire the legacy StakingToken implementation from each chain's StakingVerifier whitelist).

| # | Chain / target | Call |
|---|---|---|
| 0 | Tokenomics `0xc096362fa6f4A4B1a9ea68b1043416f3381ce300` (Ethereum) | `changeManagers(0, 0, 0x78Bd94F4…D83D)` — set the Tokenomics **dispenser** manager to the Dispenser proxy (zero `treasury`/`depository` args left unchanged) |
| 1 | Treasury `0xa0DA53447C0f6C4987964d8463da7e6628B30f82` (Ethereum) | `changeManagers(0, 0, 0x78Bd94F4…D83D)` — set the Treasury **dispenser** manager to the same proxy; authorises it for `withdrawToAccount` |
| 2 | Dispenser proxy `0x78Bd94F48CAe623CC74828eCbFEBE3bDF428D83D` (Ethereum) | `setPauseState(0)` — **Unpaused** |
| 3 | AMB foreign bridge `0x4C36d291…` → HomeMediator → Gnosis marketplace `0x735FAAb1…` | `setMechFactoryStatuses([0x65fd74C2…], [false])` — disable the native subscription factory |
| 4 | FxRoot `0xfe5e5D36…` → FxGovernorTunnel → Polygon marketplace `0x343F2B00…` | `setMechFactoryStatuses([0x43fB32f2…], [false])` — disable the USDC subscription factory |
| 5 | L1CrossDomainMessenger `0x25ace71c…` → OptimismMessenger → Optimism marketplace `0x46C0D07F…` | `setMechFactoryStatuses([0x02C26437…], [false])` — disable the USDC subscription factory |
| 6 | L1CrossDomainMessenger `0x866E82a6…` → OptimismMessenger → Base marketplace `0xf24eE42e…` | `setMechFactoryStatuses([0x847bBE8b…, 0x7beD01f8…], [false, false])` — disable the native and USDC subscription factories |
| 7 | AMB foreign bridge `0x4C36d291…` → HomeMediator → Gnosis StakingVerifier `0x1D59DadE…404C` | `setImplementationsStatuses([0x9fFC6B45…6701], [false], true)` — remove the legacy StakingToken implementation from the whitelist; `setCheck=true` keeps the whitelist check enforced |
| 8 | L1CrossDomainMessenger `0x866E82a6…` → OptimismMessenger → Base StakingVerifier `0x10c5525F…CAd4` | `setImplementationsStatuses([0x64003846…182F], [false], true)` — remove the legacy StakingToken implementation from the whitelist; `setCheck=true` keeps the whitelist check enforced |

**Pre-computed proposalId:** `0x4e077e4b38e1896e9149d343b901d4296871b222499116bd9932b5940e6228b4`
**descriptionHash:** `0x5d0100d029f70b7cc22f3cc4755a62b6aeb2c29acdea95e5527b437a2ef1d905`
**Total ETH value:** `0` wei (the bridge dispatches are AMB / FxPortal / OP-stack, which carry no L1 value)

## Status — submitted on-chain

Submitted to GovernorOLAS `0x060D0CBdDFb0498d610E2EF55C01516B5B1251E6` on **2026-12-08 19:46:23 UTC**
(submission tx `0xf8da513babc59a3c47c87adfec6b72098f01a898ca9eca6738b306a206a46225`, block 26,587,648; proposer
Safe nonce 242). The on-chain proposalId equals the committed `0x4e077e4b…228b4`, so `main` documents exactly
the proposal that is live.

- Voting opens ~**2026-12-10 15:29 UTC** (snapshot block 26,600,739) and closes ~**2026-12-13 08:55 UTC**
  (deadline block 26,620,375) — `votingDelay` 13,091 blocks, `votingPeriod` 19,636 blocks.
- With the `governorDelay` of 157,092 s (~43.64 h), earliest execution is ~**2026-12-15 04:32 UTC**.

## Reproduce & verify

```bash
# 1) Build: emits the three target/value/calldata entries, descriptionHash and proposalId
forge script scripts/proposals/proposal_20/Proposal20.s.sol:Proposal20 --sig "run()"

# 2) Assert the committed artifacts AGREE with the builder (no RPC): calldata.json + description.txt ==
#    builder (same entry count, so an appended action is caught), and the recomputed
#    proposalId/descriptionHash == the committed constants
forge test --match-contract Proposal20Artifacts -vv

# 3) Regenerate the decoded HTML from calldata.json and confirm it is byte-identical to the committed file
node scripts/proposals/proposal_20/annotate.js "Proposal 20 — protocol maintenance"
git diff --exit-code scripts/proposals/proposal_20/proposal_20.html
```

`annotate.js` decodes each bridged entry down to its inner call — `setMechFactoryStatuses(…, false)` (entries 3–6) or `setImplementationsStatuses([impl], [false], true)` (entries 7–8) — and recomputes the proposalId independently (ethers), so the HTML, `calldata.json` and the Forge builder all agree on `0x4e077e4b…`.

`run()` and `annotate.js` both print the proposalId, and it matches the live
`GovernorOLAS.hashProposal(targets, values, calldatas, descriptionHash)`.

## Fork test

```bash
ETH_RPC_URL=<rpc> forge test --match-contract Proposal20ForkL1 -vv   # executes all 9 entries as the Timelock
# destination legs — reproduce the real bridge delivery through each chain's mediator.
# Forks are pinned to pre-execution blocks (TEST_RECORD.md), so an ARCHIVE RPC is required:
GNOSIS_RPC_URL=<archive> POLYGON_RPC_URL=<archive> OPTIMISM_RPC_URL=<archive> BASE_RPC_URL=<archive> \
  forge test --match-contract Proposal20NvmLegs -vv
GNOSIS_RPC_URL=<archive> BASE_RPC_URL=<archive> \
  forge test --match-contract Proposal20VerifierLegs -vv
```

- **`Proposal20ForkL1`** executes all 9 entries as the Timelock. It asserts, pre→post: Tokenomics `dispenser` `0x5650300f… → 0x78Bd94F4…`; Treasury `dispenser` `0x5650300f… → 0x78Bd94F4…`; the Dispenser proxy `paused() 2 → 0`; and that the **old** Dispenser can no longer pull from the Treasury. The six bridge dispatches (entries 3–8) execute without reverting.
- **`Proposal20NvmLegs`** forks each destination chain and **delivers the proposal's own L1 entry through the governance mediator's bridge entrypoint** (`processMessageFromForeign` / `processMessageFromSource` / `processMessageFromRoot`) as the chain's relayer, with the cross-domain sender spoofed to the Timelock. It asserts the entry dispatches via the expected L1 entrypoint, `owner() == mediator`, the L2 gas fits the 2M bridged limit, and every targeted Nevermined factory flips `mapMechFactories` from `true` (enabled) to `false` (disabled). The bridge wrapper is byte-identical to proposal 17's already-executed marketplace legs.
- **`Proposal20VerifierLegs`** forks Gnosis and Base and delivers entries 7–8 the same way (shared `Proposal20LegBase`), asserting the legacy StakingToken implementation flips `mapImplementations` from `true` (whitelisted) to `false` (removed) while `implementationsCheck` **remains `true`** (the whitelist stays enforced).

Pinned fork block, hash, command and result are in [`TEST_RECORD.md`](./TEST_RECORD.md). (The CI workflow excludes `test/proposals/*`, so these results travel with the proposal.)

### Simulation boundaries

- `Proposal20ForkL1` executes the three entries while impersonating the Timelock. It validates the target
  calls and the resulting on-chain state (both managers repointed, the proxy unpaused, the old Dispenser no
  longer authorised to withdraw from the Treasury). It does **not** exercise the GovernorOLAS propose → vote →
  queue flow or the Timelock min-delay — the end-to-end `execute()` fork-simulation through the Governor and
  Timelock is run at submission time (proposal checklist, step 4).
- It asserts the manager/authorisation and pause state transitions directly. A full dev-incentive claim and a
  staking-incentive settlement against the newly-active Dispenser proxy are exercised by that submission-time
  `execute()` simulation rather than re-staged here (both require live epoch/nominee state).

## Execution gates

Submit early to pipeline (fixed calldata). Once queued, `GovernorOLAS.execute` is **permissionless** — anyone can
call it, so the items below are a **preferred ordering, not an enforceable hold**. Gate 2 is the one real
pre-execution requirement (the recorded `execute()` rehearsal):

1. **Reserve-receipt reconciliation (preference, timing-only).** Proposal 20 repoints L1 to the new Dispenser
   proxy and unpauses it. It reads cleaner to execute **after** proposal 19's withheld amounts have landed on the
   new L1 proxy — read `mapChainIdWithheldAmounts(chainId)` on `0x78Bd94F4…` and confirm each equals the
   post-replay, bridge-normalised credit (Gnosis after its permissionless relay; not-yet-credited chains read 0).
   But executing first is **safe**: `Dispenser.syncWithheldAmount` does not depend on the pause state or the
   manager wiring, so late syncs still credit. The only effect is timing — a staking-incentive claim for a
   chain whose credit hasn't landed yet is paid **in full** instead of netted; once the credit lands, later
   claims net against it and the over-paid portion is returned via `refundFromStaking`. So this is an ordering
   preference, not a precondition (the migrate-landed half is already met 8/8).
2. **Governor/Timelock + dev/staking claim rehearsal (required, recorded).** Run the full `execute()` fork
   simulation through GovernorOLAS + the Timelock (not just the direct-call `Proposal20ForkL1`), then — against the
   newly-active proxy — rehearse a **dev-incentive claim** and a **staking-incentive settlement** and confirm they
   pay out non-zero (the new Dispenser dropped the default-param fallback, so also assert the current epoch's
   `StakingPoint` carries non-zero `maxStakingIncentive`/`minStakingWeight`). Record the evidence before executing.
3. **Celo consumer-release prerequisite (for proposal 18 / the ① Celo wrapper revoke).** Confirm the Celo consumer
   releases are live and smoke-tested before that revoke executes; carried here in the execution instructions.
4. **Execution order.** Proposal 20 executes **after** proposal 19 (the L2 migration) — see proposal 19's gates.
5. **NVM legs (entries 3–6) carry no extra gate.** The Nevermined factory retirement is independent of the dispenser cutover: `setMechFactoryStatuses(…, false)` only removes the factory from the marketplace allowlist, which blocks **new** mech creation via that factory; existing mechs and subscription users are unaffected (`mapMechFactories` is read only in `createMech`). The legs are bundled here for efficiency, so they inherit proposal 20's execution timing but add no reserve-receipt dependency of their own.
6. **Verifier legs (entries 7–8) carry no extra gate.** Removing the legacy StakingToken implementation from the Gnosis/Base verifier whitelist (`setImplementationsStatuses([impl], [false], true)`) only affects **new** staking-instance deployment validation — `verifyImplementation`/`verifyInstance` are read by the `StakingFactory` when a *new* proxy is created against that implementation; already-deployed instances are unaffected. `setCheck=true` leaves `implementationsCheck == true`, so the whitelist stays enforced (passing `false` there would disable the check for all implementations and is **not** what this proposal does — asserted by `Proposal20VerifierLegs`). Independent of the dispenser cutover; bundled here for efficiency only.

`Proposal20ForkL1` covers the manager/authorisation and pause-state transitions; the end-to-end claim rehearsal
above is the submission-time `execute()` simulation (proposal checklist, step 4).

## Notes
- `changeManagers` on both Tokenomics and Treasury takes the dispenser as its **third** argument and skips any
  zero-address argument (`if (_x != address(0))`), so `changeManagers(0, 0, proxy)` updates **only** the
  dispenser and leaves the other managers untouched — verified against the deployed source.
- Entry (c) unpausing is accepted because the proxy's `voteWeighting` is already bound (it rejects
  `setPauseState` while `voteWeighting == 0`). Dev-incentive claims resume on execution; staking-incentive flow
  resumes once gauges are nominated and an epoch passes.
- `description.txt` carries the Autonolas DAO Constitution reference and must match the builder constant
  byte-for-byte (asserted by `Proposal20Artifacts`).
