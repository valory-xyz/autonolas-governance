# Proposal 19 — L2 staking target dispenser migration (+ legacy Celo wrapped-token recovery)

Fifteen actions. For **eight chains** the mediator (which owns both the old and new dispenser) runs a
four-call batch — **pause** the old dispenser, **migrate** its OLAS balance to the new dispenser, set the
new dispenser's **withheld amount** to that balance, and **sync** it back to the Ethereum Dispenser — plus
a separate **legacy Celo** leg that bridges a superseded wrapped-OLAS balance back to Ethereum and burns it.

| entry | chain | route | action |
|---|---|---|---|
| 0 | Polygon | FxRoot → FxGovernorTunnel | migrate, restore 98,400.9117 OLAS |
| 1 | Gnosis | AMB → HomeMediator | migrate, restore 2,666,270.9086 OLAS (request/relay sync) |
| 2 | Optimism | OP-stack L1CDM | migrate, restore 224,731.6378 OLAS |
| 3 | Base | OP-stack L1CDM | migrate, restore 1,379,805.7863 OLAS |
| 4 | Celo | OP-stack L1CDM | migrate, restore 724.8032 OLAS |
| 5 | Mode | OP-stack L1CDM | migrate, restore 703,245.0272 OLAS |
| 6–9 | Arbitrum | 4 retryable tickets (its Inbox) | migrate, restore 724.8032 OLAS |
| 10–13 | **Robinhood** | 4 retryable tickets (its Inbox) | migrate, restore **20,820.4836 OLAS** |
| 14 | **Celo (legacy)** | OP-stack L1CDM | pause legacy dispenser, migrate wrapped OLAS to the mediator, **bridge it back to Ethereum (Wormhole) to the OLAS Burner** — **38,627.2796** wrapped OLAS burned |

**proposalId:** `0xede4f49d7410554bd9bed94a20d5e906a41a210af87c72b5e5b2d308de4c2859`
**descriptionHash:** `0x41bfb0406e08bf379f0bc1776757b3ec144c1e87035546e6e1db0deba5c75907`
**Total ETH value:** `840000000000000` wei (0.00084 ETH) — **eight** retryable tickets (Arbitrum + Robinhood) at `0.000105` each.

## The amounts are PARAMETERS — re-verify before executing

`updateWithheldAmountMaintenance` and the legacy-Celo `approve`/`transferTokens` store the supplied figure
**without reading the token balance**. Each amount above must equal the live balance at execution. The
committed figures are Phase-0 reads (2026-11-29 / Robinhood & legacy Celo 2026-11-30) and must be re-confirmed
immediately before execution. The legacy-Celo amount is bridged through Wormhole, which truncates sub-1e10-wei
dust (left with the mediator) — expected and negligible.

## Legacy Celo recovery (entry 14) — bridge back and burn

The superseded Celo dispenser `0xb4096d…` holds **Wormhole-wrapped canonical OLAS** (`chainId 2` / nativeContract
= Ethereum OLAS). Entry 14 pauses it, migrates the wrapped OLAS to the Celo mediator, approves the Celo Wormhole
token bridge, and calls `transferTokens(…, recipientChain = 2, recipient = OLAS Burner 0x51eb65…)`. That **burns
the wrapped OLAS on Celo** and emits a Wormhole VAA; downstream (permissionless) `completeTransfer(VAA)` on
Ethereum releases the canonical OLAS to the Burner, and `Burner.burn()` reduces supply. This asset is kept
**accounting-separate** from the current-token withheld sync (it never touches `mapChainIdWithheldAmounts`).

## Tests

- **`Proposal19Artifacts`** (no RPC): `calldata.json` + `description.txt` **equal the builder** (15 entries), total
  value + ids == committed. ✅
- **`Proposal19ForkL1`** (Ethereum fork): executes all 15 entries as the Timelock; bridge entrypoints and the
  eight funded Inbox tickets accept; Timelock spends exactly `sum(values)`. ✅
- **`Proposal19L2Legs`** (one fork per chain): replays the builder's exact bridged batch on **all eight** chains
  and asserts the end state (old paused + emptied, new holds the migrated balance, withheld set/armed); plus the
  **legacy Celo** leg (legacy paused + emptied, wrapped OLAS burned off Celo — `totalSupply` drops) and two
  hardening tests below. Each leg also asserts the old dispenser's **live balance == the committed amount**. ✅
- **`Proposal19ArbitrumOrdering`** (#5): delivering `migrate` before `pause` **reverts** — the destination enforces
  the one hard ordering dependency, so an out-of-order retryable redemption cannot move funds (it buffers for
  ordered redemption). ✅
- **`Proposal19PolygonGasBudget`** (#3): the 4-call Polygon batch **fits** the real ~160,000-gas FxPortal
  StateReceiver budget and completes (unlike the proposal-1 7-call batch, which exceeded it). If a future
  delivery ever exceeds the budget, a permissionless replay (as in proposal 1) is the completion step. ✅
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
4. **Arbitrum & Robinhood:** the operator redeems each chain's four tickets **in order** (pause → migrate →
   restore → sync) within the 7-day window; an out-of-order auto-redeem reverts and buffers.
5. **Gnosis:** entry 1 arms `requestWithheldAmountSync`; run the permissionless `relayWithheldAmountSync` once the
   AMB is idle.
6. **Legacy Celo:** after execution, relay the Wormhole VAA on Ethereum (`completeTransfer`) and call
   `Burner.burn()` — both permissionless. Re-verify the legacy balance equals the committed amount first.

Each current-token sync reports the migrated withheld amount to the Ethereum Dispenser's
`mapChainIdWithheldAmounts`, so future staking-incentive transfers are netted against the balance each chain holds.
