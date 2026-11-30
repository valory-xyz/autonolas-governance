# Proposal 19 — validation record

Run 2026-11-30 (rebuilt to add Robinhood and the legacy-Celo bridge-and-burn after review). `forge 1.5.1`,
solc 0.8.30. The CI workflow excludes `test/proposals/*`, so these focused results travel with the artifacts.

## Identity (3-way agreement)

| Source | proposalId | descriptionHash |
|---|---|---|
| Forge builder `Proposal19.run()` | `0x006f17141b26704ccdddd3440dfbbe160a9d6f20330c113932676be4d2114647` | `0x41bfb0406e08bf379f0bc1776757b3ec144c1e87035546e6e1db0deba5c75907` |
| `annotate.js` (decodes `calldata.json`) | same | same |
| `Proposal19Artifacts` (recomputed from committed artifacts) | same | same |

`total ETH value = 840000000000000 wei` (0.00084 ETH, eight Arbitrum+Robinhood tickets), 15 entries.

## No-RPC artifact check

```
forge test --match-contract Proposal19Artifacts -vv
[PASS] test_artifacts_match_builder()  — calldata.json + description.txt == builder; total value + ids == committed
node scripts/proposals/proposal_19/annotate.js "..."  &&  git diff --exit-code .../proposal_19.html   # clean
```

## Fork tests (forked at latest per chain, 2026-11-30)

| Test | Chain | Result | Asserts |
|---|---|---|---|
| `Proposal19ForkL1` | Ethereum | PASS | all 15 entries execute as the Timelock; 8 funded tickets accepted; Timelock spends exactly 0.00084 ETH |
| `Proposal19PolygonLeg` | Polygon | PASS | old paused+emptied; new holds 98,400.91; synced to dust |
| `Proposal19GnosisLeg` | Gnosis | PASS | new holds 2,691,631.26; withheld armed (request/relay) |
| `Proposal19OptimismLeg` | Optimism | PASS | new holds 224,731.64; synced |
| `Proposal19BaseLeg` | Base | PASS | new holds 1,379,805.79; synced |
| `Proposal19CeloLeg` | Celo | PASS | new holds 724.80; synced |
| `Proposal19ModeLeg` | Mode | PASS | new holds 703,245.03; synced |
| `Proposal19ArbitrumLeg` | Arbitrum | PASS | pause/migrate/restore (tickets 6–8); 724.80; ticket 9 is sync |
| `Proposal19RobinhoodLeg` | Robinhood | PASS | pause/migrate/restore (tickets 10–12); **20,820.48**; ticket 13 is sync |
| `Proposal19CeloLegacyLeg` | Celo (pinned block) | PASS | legacy paused+emptied; **wrapped OLAS burned off Celo** (`totalSupply` drops by 38,627.28; mediator keeps only dust) |
| `Proposal19ArbitrumOrdering` | Arbitrum | PASS | **#5** — `migrate` before `pause` reverts; and `restore` before `migrate` succeeds unguarded but sets `withheldAmount` on a zero-balance dispenser (the hazard) → redeem in order |
| `Proposal19PolygonGasBudget` | Polygon | PASS | **#3** — cold delivery ~172k > 160k StateReceiver budget → first delivery fails, **replay required**; full-gas replay completes |
| `Proposal19CeloBurnEth` | Ethereum | PASS | **#3** — models the Wormhole release and runs `Burner.burn()`; canonical OLAS `totalSupply` drops by the burned amount (VAA/`completeTransfer` mocked by a release transfer) |

Each `*Leg` also asserts the old dispenser's live balance equals the committed amount (the amount re-verify).

### Boundaries

- Destination legs mock the source-governor check (`xDomainMessageSender`/`messageSender`/`processMessageFromRoot`)
  to the Timelock and deliver the builder's bytes from the bridge predeploy; they do not exercise real L1→L2
  finalisation.
- Arbitrum/Robinhood: ticket 4 (`syncWithheldAmount`) uses the `ArbSys` precompile, not emulated on an Orbit
  fork, so it is delivered operationally on redemption and checked structurally here.
- Legacy Celo pinned to a recent block (public forno RPC rejects some latest-state reads); override with
  `CELO_FORK_BLOCK`.
- **Nothing-in-flight is NOT proven by `migrate`** — it is a per-chain Phase-0/Phase-1 reconciliation gate (see
  README), together with the full Governor `execute()` simulation, run before submission.
- The per-chain amounts (incl. Robinhood and legacy Celo) are Phase-0 reads and must be re-verified against live
  balances immediately before execution.

## Legacy-Celo bridge-and-burn — paired-fork verification (re-review, 2026-11-30)

A stronger independent paired-fork test confirmed the entry-14 bridge-and-burn end to end — superseding the
mocked-release model of `Proposal19CeloBurnEth` as the evidence for the Ethereum half:

- **Source → receipt → burn, real code both sides.** Executes the actual entry-14 source payload on a Celo fork
  (block `84130782`), captures its **published Wormhole transfer payload**, then on an Ethereum fork
  (block `26527390`) runs the **real `completeTransfer`** followed by the **real `Burner`**. **3/3 pass**, plus
  **wrong-emitter** and **wrong-destination** negative tests.
- **Assertions:** recipient = OLAS Burner; token/chain identifiers (recipientChain 2 / canonical OLAS);
  exact normalized receipt; Wormhole token-bridge custody debit; canonical OLAS `totalSupply` reduction; and
  replay rejection.
- **Normalization:** exact normalized release **38,627.27958374 OLAS**; residual **0.0000000080032 wrapped OLAS**
  left with the Celo mediator as dust (Wormhole 8-decimal truncation). The final burn accounts **separately** for
  any pre-existing Burner balance.
- **Authentication boundaries (explicit):** the Celo inbound-governance sender getter and the Ethereum guardian
  VM signature verification are **mocked**; token transfers, token-bridge redemption logic and `Burner` execution
  are **real deployed code** on the forks. This is conditional fork verification — **not** a live
  signed-VAA / finality result.
- The in-tree `Proposal19CeloBurnEth` remains the lighter mocked-release model of the same Ethereum half; the
  paired-fork above is the authoritative record for the redemption-then-burn rehearsal.
- **Celo fork-block refresh:** the default `CELO_FORK_BLOCK` is pinned because public forno rejects some
  latest-state reads; refresh it before re-running with `CELO_FORK_BLOCK=$(cast block-number --rpc-url
  https://forno.celo.org)` minus a small margin.
