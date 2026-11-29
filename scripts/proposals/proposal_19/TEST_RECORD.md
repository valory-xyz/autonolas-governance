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

## Fork test

| Test | Fork | Pinned block | Block hash | Result |
|---|---|---|---|---|
| `Proposal19ForkL1` | Ethereum | `26500400` | `0x71ee2791057c8793db1a55b6d3644c6867798858164b0e230bde635b4e51f4d7` | PASS |

```
ETH_RPC_URL=<rpc> forge test --match-contract Proposal19ForkL1 -vv
[PASS] test_execute_L1()
  all 10 entries executed as the Timelock without reverting;
  6 mediator bridge calls accepted (FxRoot, AMB, 4x OP-stack L1CDM);
  4 Arbitrum Inbox.createRetryableTicket accepted at fork base fee;
  Timelock spent exactly 420000000000000 wei (= sum of the 4 ticket values).
```

### Simulation boundaries

- `Proposal19ForkL1` validates the **L1 dispatch** only (the entrypoints accept the messages and the funded
  tickets). It does **not** exercise real L1→L2 delivery or the destination batches.
- **Destination (L2) leg fork tests are pending** (see README) — one per bridge family, replaying the builder's
  exact bridged batch on the forked destination chain and asserting pause/migrate/withheld-restore end state.
  These, plus the full Governor `execute()` simulation, run before submission (proposal checklist step 4).
- The per-chain restore amounts are Phase-0 reads and **must be re-verified against live balances immediately
  before execution** — the setter stores them without reading the token balance.
