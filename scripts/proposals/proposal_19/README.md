# Proposal 19 — L2 staking target dispenser migration (+ legacy Celo wrapped-token recovery)

Fifteen actions. For **eight chains** the mediator (which owns both the old and new dispenser) runs a
four-call batch — **pause** the old dispenser, **migrate** its OLAS balance to the new dispenser, set the
new dispenser's **withheld amount** to that balance, and **sync** it back to the Ethereum Dispenser — plus
a separate **legacy Celo** leg that bridges a superseded wrapped-OLAS balance back to Ethereum and burns it.

| entry | chain | route | action |
|---|---|---|---|
| 0 | Polygon | FxRoot → FxGovernorTunnel | migrate, restore 98,400.9117 OLAS |
| 1 | Gnosis | AMB → HomeMediator | migrate, restore 2,691,631.2647 OLAS (request/relay sync) |
| 2 | Optimism | OP-stack L1CDM | migrate, restore 224,731.6378 OLAS |
| 3 | Base | OP-stack L1CDM | migrate, restore 1,379,805.7863 OLAS |
| 4 | Celo | OP-stack L1CDM | migrate, restore 724.8032 OLAS |
| 5 | Mode | OP-stack L1CDM | migrate, restore 703,245.0272 OLAS |
| 6–9 | Arbitrum | 4 retryable tickets (its Inbox) | migrate, restore 724.8032 OLAS |
| 10–13 | **Robinhood** | 4 retryable tickets (its Inbox) | migrate, restore **20,820.4836 OLAS** |
| 14 | **Celo (legacy)** | OP-stack L1CDM | pause legacy dispenser, migrate wrapped OLAS to the mediator, **bridge it back to Ethereum (Wormhole) to the OLAS Burner** — **38,627.2796** wrapped OLAS burned |

**proposalId:** `0x006f17141b26704ccdddd3440dfbbe160a9d6f20330c113932676be4d2114647`
**descriptionHash:** `0x41bfb0406e08bf379f0bc1776757b3ec144c1e87035546e6e1db0deba5c75907`
**Total ETH value:** `840000000000000` wei (0.00084 ETH) — **eight** retryable tickets (Arbitrum + Robinhood) at `0.000105` each.

## The amounts are PARAMETERS — re-verify before executing

`updateWithheldAmountMaintenance` and the legacy-Celo `approve`/`transferTokens` store the supplied figure
**without reading the token balance**. Each amount above must equal the live balance at execution. The
committed figures are Phase-0 reads (2026-11-29 / Robinhood & legacy Celo 2026-11-30) and must be re-confirmed
immediately before execution. The legacy-Celo amount is bridged through Wormhole, which truncates sub-1e10-wei
dust (left with the mediator) — expected and negligible.

**Updated for the 2026-11-30 old-dispenser settlement.** The staking-incentive settlement executed on
2026-11-30 (the outstanding `claimStakingIncentivesBatch` / `retain` calls on the old Ethereum dispenser)
bridged all of its settled incentives to **Gnosis** — the only chain with outstanding incentives this cycle.
Its old target-dispenser balance rose from the Phase-0 `2,666,270.9086` to **`2,691,631.2647`** (both
deliveries completed; dispenser paused with `withheldAmount` == balance), and the Gnosis amount above is
updated accordingly (`proposalId` regenerated). The other chains received no settled incentive and are
unchanged. The amounts nonetheless remain **execution-time parameters**: re-confirm every old target-dispenser's
live OLAS balance immediately before execution per the standard rule. Same
"amounts are parameters" rule, with a known new cause — do not execute on the figures below.

## Legacy Celo recovery (entry 14) — bridge back and burn

The superseded Celo dispenser `0xb4096d…` holds **Wormhole-wrapped canonical OLAS** (`chainId 2` / nativeContract
= Ethereum OLAS). Entry 14 pauses it, migrates the wrapped OLAS to the Celo mediator, approves the Celo Wormhole
token bridge, and calls `transferTokens(…, recipientChain = 2, recipient = OLAS Burner 0x51eb65…)`. That **burns
the wrapped OLAS on Celo** and emits a Wormhole VAA; downstream (permissionless) `completeTransfer(VAA)` on
Ethereum releases the canonical OLAS to the Burner, and `Burner.burn()` reduces supply. This asset is kept
**accounting-separate** from the current-token withheld sync (it never touches `mapChainIdWithheldAmounts`).

**Scope note — this expands the public runbook.** The runbook (`dispenser_migration_runbook_public.md`) specifies
migrating this balance into DAO-controlled Celo custody and deferring any conversion/redemption to a separate
decision. This proposal instead completes the recovery as a **bridge-back-and-burn** (supply reduction). The
runbook should be updated to match this final scope (separate PR in `autonolas-tokenomics`).

**Completion steps after execution (permissionless):**
1. **VAA:** fetch the Wormhole VAA for the Celo `transferTokens` (sequence from the `LogMessagePublished` event /
   Wormhole core bridge; it is a token-transfer VAA to recipient = the Burner on Ethereum, chain 2).
2. **Receipt:** call `completeTransfer(VAA)` on the Ethereum Wormhole token bridge (`0x3ee18B2…`) — it releases the
   canonical OLAS from its locked custody (balance confirmed ≥ the amount) to the Burner. Confirm the Burner's
   OLAS balance increased by the released amount.
3. **Burn:** call `Burner.burn()` (`0x51eb65…`) and confirm canonical OLAS `totalSupply` dropped.
4. **Dust accounting:** Wormhole normalises transfers to 8 decimals, so sub-`1e10`-wei precision is **truncated and
   left with the Celo mediator** (`0xC14E191A…`) as wrapped-OLAS dust (< 1e-8 OLAS) — expected and negligible; the
   released/burned amount is the normalised value, not the exact 18-decimal figure. Record the residual.

The destination fork test (`Proposal19CeloLegacyLeg`) is pinned to a recent Celo block because the public forno RPC
rejects some latest-state reads; **refresh it** by setting `CELO_FORK_BLOCK` to a current block (`cast block-number
--rpc-url https://forno.celo.org`, minus a small margin) when re-running before submission.

## Tests

- **`Proposal19Artifacts`** (no RPC): `calldata.json` + `description.txt` **equal the builder** (15 entries), total
  value + ids == committed. ✅
- **`Proposal19ForkL1`** (Ethereum fork): executes all 15 entries as the Timelock; bridge entrypoints and the
  eight funded Inbox tickets accept; Timelock spends exactly `sum(values)`. ✅
- **`Proposal19L2Legs`** (one fork per chain): replays the builder's exact bridged batch on **all eight** chains
  and asserts the end state (old paused + emptied, new holds the migrated balance, withheld set/armed); plus the
  **legacy Celo** leg (legacy paused + emptied, wrapped OLAS burned off Celo — `totalSupply` drops) and two
  hardening tests below. Each leg also asserts the old dispenser's **live balance == the committed amount**. ✅
- **`Proposal19ArbitrumOrdering`** (#5, Arbitrum/Robinhood): `migrate` before `pause` **reverts** (the one hard
  on-chain guard). `restore` before `migrate`, however, **succeeds unguarded** and sets the new dispenser's
  `withheldAmount` while it still holds **zero** migrated balance — so a `sync` landing before `migrate` would
  report an L1 credit not yet backed on the new side. There is no contract-level guard for that order, so the
  **safe dependency is operational**: the operator MUST confirm each chain's `migrate` landed (new holds the
  balance) before redeeming `restore`, and `restore` before `sync`. Both cases are tested. ✅
- **`Proposal19CeloBurnEth`** (#3, Ethereum side): rehearses the second half of the legacy-Celo burn — models the
  Wormhole release (canonical OLAS from the bridge's locked custody to the Burner; backing confirmed > 2.1M OLAS)
  and exercises the permissionless `Burner.burn()`, asserting `totalSupply` drops by the burned amount. **Mocking
  boundary:** `completeTransfer` needs a guardian-signed VAA that cannot be produced in a fork, so the release is
  modelled by a transfer of the released amount to the Burner. ✅
- **`Proposal19PolygonGasBudget`** (#3): the 4-call Polygon batch costs ~**172k** gas on a **cold** fork (before
  StateReceiver/FxChild overhead), so it does **not** fit the ~160,000-gas FxPortal StateReceiver budget — the
  **first delivery fails and a permissionless replay is a REQUIRED completion step** (as in proposal 1). The test
  asserts cold gas > 160k and that the full-gas replay completes the migration. ✅
- Arbitrum/Robinhood leg tests deliver tickets 1–3 (pause/migrate/restore) and check the sync ticket
  structurally: their L2→L1 sync uses the `ArbSys` precompile, which forge does not emulate on an Orbit fork.

### Nothing-in-flight / queue reconciliation — a pre-execution gate, NOT proven by `migrate`

A successful `migrate()` sweeps the balance **regardless** of queued or still-in-flight messages; it does **not**
prove historical deliveries are complete or that `queuedHashes` is empty. Before executing, perform the
runbook's Phase-0/Phase-1 reconciliation **per chain**: confirm every batch the old L1 processor sent has
landed (nonces `0..stakingBatchNonce()-1` delivered), list any still-queued request (`queuedHashes` true), and
drain/replay them on the L2 side first. A non-zero L1 `mapChainIdWithheldAmounts` value must be reconciled, not
copied. (Phase-0 showed each chain's balance == `withheld(L2) + withheld(L1 view)`, i.e. no un-withheld OLAS,
but that is evidence to re-confirm at execution, not a substitute for the in-flight proof.)

## Sequencing & pre-execution gates

1. **Executes after the old stack is settled and paused** (the prior proposal that pauses old staking-incentive
   distribution), so no new staking batch bridges mid-migration.
2. **Nothing-in-flight + amounts:** run the per-chain reconciliation above and re-run `Proposal19L2Legs` to
   re-confirm each committed amount against the live balance, immediately before executing.
3. **Fund the Timelock** with ≥ `sum(values)` (0.00084 ETH) for the eight retryable tickets.
4. **Arbitrum & Robinhood — ordering is operational, not enforced by reverts.** The operator redeems each
   chain's four tickets **in order** (pause → migrate → restore → sync) within the 7-day retryable window.
   Only `migrate` is hard-guarded (it reverts unless `pause` has landed); `restore` and `sync` are **not**
   guarded against running early — `restore` before `migrate` succeeds and sets an *unbacked* `withheldAmount`,
   and a `sync` arriving before `migrate` would report an unbacked L1 credit (`Proposal19ArbitrumOrdering`).
   So safe ordering is an **operational requirement**, not something out-of-order auto-redeem will always revert.
   Retryable mechanics: each ticket auto-redeems once; a **failed** auto-redeem (e.g. underpriced gas) is
   **manually redeemable** within the 7-day window; a ticket that **expires** unredeemed leaves that OLAS on the
   old dispenser (safe) and must be re-ticketed. **Before proposal 20 executes**, confirm per chain that
   `migrate` landed (new dispenser holds the balance) **and** the L1 reserve receipt is reconciled
   (`mapChainIdWithheldAmounts` equals the migrated, bridge-normalised amount).
5. **Gnosis:** entry 1 arms `requestWithheldAmountSync`; run the permissionless `relayWithheldAmountSync` once the
   AMB is idle.
5b. **Polygon:** the 4-call batch exceeds the ~160k FxPortal StateReceiver budget, so the first delivery will
   fail; a **permissionless replay** of the failed state-sync with adequate gas is a **required** completion step
   (as in proposal 1). Confirm the batch applied on Polygon (old emptied, new holds the balance) afterward.
6. **Legacy Celo:** after execution, relay the Wormhole VAA on Ethereum (`completeTransfer`) and call
   `Burner.burn()` — both permissionless. Re-verify the legacy balance equals the committed amount first.

Each current-token sync reports the migrated withheld amount to the Ethereum Dispenser's
`mapChainIdWithheldAmounts`, so future staking-incentive transfers are netted against the balance each chain holds.
