# Proposal 19 — validation record

Run 2026-11-29. `forge 1.5.1`, solc 0.8.30 (profile default). The CI workflow excludes
`test/proposals/*`, so these focused results are retained here with the proposal artifacts.

## Identity (3-way agreement)

| Source | proposalId | descriptionHash |
|---|---|---|
| Forge builder `Proposal19.run()` | `0xc07e6717b231dcc62a8b63df62dc43f9b61432912a86d598e60100df70797c00` | `0xdde908547b31b8436ebcad2f019d29e7c53853335b4cfd654662cc8f79ca4e5a` |
| `annotate.js` (decodes `calldata.json`) | same | same |
| `Proposal19Artifacts` (recomputed from committed artifacts) | same | same |

`total ETH value = 420000000000000 wei` (0.00042 ETH, four Arbitrum tickets), 10 entries.

## Automated artifact check (no RPC)

```
forge test --match-contract Proposal19Artifacts -vv
[PASS] test_artifacts_match_builder()  — calldata.json + description.txt == builder; total value + ids == committed
```

HTML regeneration is byte-identical to the committed file:
```
node scripts/proposals/proposal_19/annotate.js "Proposal 19 — L2 staking dispenser migration"
git diff --exit-code scripts/proposals/proposal_19/proposal_19.html   # clean
```

## Fork tests

### L1 dispatch

| Test | Fork | Pinned block | Block hash | Result |
|---|---|---|---|---|
| `Proposal19ForkL1` | Ethereum | `26500400` | `0x71ee2791057c8793db1a55b6d3644c6867798858164b0e230bde635b4e51f4d7` | PASS |

```
[PASS] test_execute_L1()
  all 10 entries executed as the Timelock without reverting;
  6 mediator bridge calls accepted (FxRoot, AMB, 4x OP-stack L1CDM);
  4 Arbitrum Inbox.createRetryableTicket accepted at fork base fee;
  Timelock spent exactly 420000000000000 wei (= sum of the 4 ticket values).
```

### Destination (L2) legs — `Proposal19L2Legs`, forked at latest per chain (2026-11-29)

Each leg takes the EXACT bytes the bridge would deliver out of `buildProposal()`, delivers them from that
chain's bridge predeploy (source governor mocked to the Timelock), and asserts the migration end state. Each
leg also asserts the **old dispenser's live OLAS balance == the committed restore amount** (the re-verify), and
that `migrate` is **not blocked by queued/in-flight state** (it succeeds) — so this suite doubles as the amount
re-verification and the nothing-in-flight check. Re-run immediately before executing.

| Leg | Route | Result | End state asserted |
|---|---|---|---|
| `test_polygon` | FxRoot → FxGovernorTunnel | PASS | old paused+emptied; new holds 98,400.9117 OLAS; withheld synced to dust |
| `test_gnosis` | AMB → HomeMediator | PASS | old paused+emptied; new holds 2,666,270.9086 OLAS; withheld armed (request/relay) |
| `test_optimism` | OP-stack L1CDM | PASS | old paused+emptied; new holds 224,731.6378 OLAS; withheld synced to dust |
| `test_base` | OP-stack L1CDM | PASS | old paused+emptied; new holds 1,379,805.7863 OLAS; withheld synced to dust |
| `test_celo` | OP-stack L1CDM | PASS | old paused+emptied; new holds 724.8032 OLAS; withheld synced to dust |
| `test_mode` | OP-stack L1CDM | PASS | old paused+emptied; new holds 703,245.0272 OLAS; withheld synced to dust |
| `test_arbitrum_migrate_and_restore` | aliased Timelock (tickets 6–8) | PASS | old paused+emptied; new holds 724.8032 OLAS; withheld restored; ticket 9 is `syncWithheldAmount` |

### Simulation boundaries

- The destination legs mock the source-governor check (`xDomainMessageSender` / `messageSender` /
  `processMessageFromRoot` sender) to the Timelock and deliver the builder's bytes directly from the bridge
  predeploy; they do not exercise real L1→L2 finalisation or the bridge's gas-forward budget.
- **Arbitrum:** the fork test delivers `pause`/`migrate`/`updateWithheldAmountMaintenance` (tickets 6–8) and
  checks ticket 9 structurally. Ticket 9's `syncWithheldAmount` sends its L2→L1 message through the `ArbSys`
  precompile (`0x64`), which forge does not emulate on an Arbitrum fork; it is the same `syncWithheldAmount`
  exercised on the OP-stack legs, and its ArbSys send is validated operationally on redemption.
- The full Governor `execute()` simulation through the Governor + Timelock runs before submission (checklist step 4).
