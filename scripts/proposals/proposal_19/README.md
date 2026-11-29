# Proposal 19 — L2 staking target dispenser migration

Ten actions across seven chains. For each chain, through its bridge, the mediator (which owns both the
old and the new dispenser) runs a four-call batch: **pause** the old dispenser, **migrate** its OLAS
balance to the new dispenser, set the new dispenser's **withheld amount** to that balance, and **sync**
it back to the Ethereum Dispenser. Only the four Arbitrum entries carry ETH (to fund the retryable tickets).

| entry | chain | route | batch target(s) |
|---|---|---|---|
| 0 | Polygon | FxRoot → FxGovernorTunnel | old `0x17d9…a0d8` → new `0x3284…a8AD`, restore 98,400.9117 OLAS |
| 1 | Gnosis | AMB → HomeMediator | old `0x5b6c…d0E9` → new `0x0F99…74e2`, restore 2,666,270.9086 OLAS (request/relay sync) |
| 2 | Optimism | OP-stack L1CDM | old `0xaea9…3D85` → new `0x5050…fA55`, restore 224,731.6378 OLAS |
| 3 | Base | OP-stack L1CDM | old `0x9Ec9…b241` → new `0x6D8C…17B0`, restore 1,379,805.7863 OLAS |
| 4 | Celo | OP-stack L1CDM | old `0x4891…1582` → new `0x6F12…14Db`, restore 724.8032 OLAS |
| 5 | Mode | OP-stack L1CDM | old `0xEB56…8a80` → new `0x90b8…5c94`, restore 703,245.0272 OLAS |
| 6–9 | Arbitrum | 4 retryable tickets | pause/migrate (old `0x5953…896C`) · restore/sync (new `0x820c…7FED`), 724.8032 OLAS |

**Pre-computed proposalId:** `0xc07e6717b231dcc62a8b63df62dc43f9b61432912a86d598e60100df70797c00`
**descriptionHash:** `0xdde908547b31b8436ebcad2f019d29e7c53853335b4cfd654662cc8f79ca4e5a`
**Total ETH value:** `420000000000000` wei (0.00042 ETH) — four Arbitrum tickets at `0.000105` each

## The withheld amounts are PARAMETERS — re-verify before executing

Unlike a plain `syncWithheldAmount` (which reads the balance at execution), `updateWithheldAmountMaintenance`
**stores the supplied figure without reading the token balance**. Each per-chain amount above must equal the
old dispenser's **actual OLAS balance at execution**. The committed figures are Phase-0 reads (2026-11-29) and
reconcile as `withheldAmount(L2) + withheld(L1 view)` on every chain. **Before executing, re-read each old
dispenser's OLAS balance and confirm it still equals the amount in `calldata.json`; rebuild if any moved.**

## Reproduce & verify

```bash
forge script scripts/proposals/proposal_19/Proposal19.s.sol:Proposal19 --sig "run()"
forge test --match-contract Proposal19Artifacts -vv     # calldata.json + description.txt == builder; ids == committed
node scripts/proposals/proposal_19/annotate.js "Proposal 19 — L2 staking dispenser migration"
git diff --exit-code scripts/proposals/proposal_19/proposal_19.html
ETH_RPC_URL=<rpc> forge test --match-contract Proposal19ForkL1 -vv    # execute all 10 as the Timelock
```

## Tests

- **`Proposal19Artifacts`** (no RPC): asserts `calldata.json` + `description.txt` **equal the builder** (10 entries,
  so an appended entry is caught), total value == committed, and the recomputed proposalId/descriptionHash ==
  committed. ✅
- **`Proposal19ForkL1`** (Ethereum fork): executes all ten entries as the Timelock, asserts none reverts and the
  Timelock spends exactly `sum(values)` on the four Arbitrum tickets. Covers the **L1 dispatch** side — the bridge
  entrypoints accept the messages and the Inbox accepts the funded tickets. ✅
- **`Proposal19L2Legs`** (one fork per chain, at latest): replays the builder's exact bridged batch on each
  destination chain (source governor mocked to the Timelock) and asserts the end state — old dispenser
  **paused + emptied**, new dispenser **holds the migrated balance**, `withheldAmount` set (synced to dust, or
  armed on Gnosis). Every leg also asserts the **old dispenser's live OLAS balance == the committed restore
  amount** and that `migrate` is **not blocked by queued/in-flight state**, so this suite doubles as the amount
  re-verification and the nothing-in-flight check. All seven legs pass. ✅ (Arbitrum delivers tickets 6–8 and
  checks ticket 9 structurally — its `syncWithheldAmount` uses the `ArbSys` precompile, not forkable; see
  TEST_RECORD.)

**Re-run `Proposal19L2Legs` immediately before executing** — it re-confirms every restore amount against live
balances and that nothing is in flight.

## Sequencing & pre-execution gates

1. **Executes after the paused-old-stack state is established** (the prior maintenance proposal that pauses L1
   staking-incentive distribution). Needed so no new staking batch bridges to an L2 mid-migration.
2. **"Nothing in flight" + restore amounts:** the `Proposal19L2Legs` suite migrates on a live fork of each chain
   and asserts the old balance == the committed restore amount, so a passing run confirms both that nothing is
   queued/in-flight blocking `migrate` and that every restore amount is current. **Re-run it immediately before
   executing** (balances equal the withheld totals today, with no un-withheld queued OLAS).
3. **Fund the Timelock** with ≥ `sum(values)` for the Arbitrum tickets.
4. **Arbitrum:** the operator redeems the four tickets **in order** (pause → migrate → restore → sync) within the
   7-day retryable window. An out-of-order auto-redeem reverts and buffers; a ticket that expires leaves that OLAS
   safely on the old Arbitrum dispenser.
5. **Gnosis:** entry 1 arms `requestWithheldAmountSync`; run the permissionless `relayWithheldAmountSync` on the new
   Gnosis dispenser separately once the AMB is idle (it reports `withheldAmount` at relay time, which entry 1 set).

Each sync reports the migrated withheld amount to the Ethereum Dispenser's `mapChainIdWithheldAmounts`, so that
subsequent staking-incentive transfers to each chain are netted against the balance it already holds.
