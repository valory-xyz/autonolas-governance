// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test, console2} from "forge-std/Test.sol";
import {Proposal19Builder} from "../../scripts/proposals/proposal_19/Proposal19.s.sol";

interface ITargetDispenserL2 {
    function withheldAmount() external view returns (uint256);
    function owner() external view returns (address);
    function olas() external view returns (address);
    function paused() external view returns (uint8);
    function syncPending() external view returns (bool);
}
interface IERC20 {
    function balanceOf(address account) external view returns (uint256);
    function totalSupply() external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
}

/// @notice Destination-chain validation for proposal 19. Each leg takes the EXACT BYTES the bridge
///         would deliver out of buildProposal() and delivers them from the chain's bridge predeploy,
///         then asserts the migration end state: old dispenser paused and emptied, new dispenser
///         holding the migrated balance with its withheld amount set (and synced, except Gnosis
///         which arms the request/relay split).
///
///         Every leg also asserts the OLD dispenser's LIVE OLAS balance equals the restore amount
///         embedded in the proposal, i.e. the committed `updateWithheldAmountMaintenance` parameter
///         is correct against current chain state (re-run this suite immediately before executing);
///         and that migrate is not blocked by queued/in-flight state, by migrating successfully.
abstract contract Proposal19LegBase is Test, Proposal19Builder {
    function _leg(uint256 i) internal pure returns (address l1Target, address l2Receiver, bytes memory delivered) {
        (address[] memory targets,, bytes[] memory calldatas,) = buildProposal();
        l1Target = targets[i];
        bytes memory args = _strip(calldatas[i]);
        bytes4 sel = bytes4(calldatas[i]);
        if (sel == bytes4(keccak256("sendMessage(address,bytes,uint32)"))) {
            (l2Receiver, delivered,) = abi.decode(args, (address, bytes, uint32));
        } else if (sel == bytes4(keccak256("requireToPassMessage(address,bytes,uint256)"))) {
            (l2Receiver, delivered,) = abi.decode(args, (address, bytes, uint256));
        } else if (sel == bytes4(keccak256("sendMessageToChild(address,bytes)"))) {
            (address tunnel, bytes memory packed) = abi.decode(args, (address, bytes));
            l2Receiver = tunnel;
            delivered =
                abi.encodeWithSignature("processMessageFromRoot(uint256,address,bytes)", uint256(1), TIMELOCK, packed);
        } else {
            revert("unrecognised L1 selector");
        }
    }

    /// @dev For Arbitrum: pull (to, data) out of a createRetryableTicket entry.
    function _arb(uint256 i) internal pure returns (address to, bytes memory data) {
        (, , bytes[] memory calldatas,) = buildProposal();
        (to,,,,,,, data) = abi.decode(_strip(calldatas[i]), (address, uint256, uint256, address, address, uint256, uint256, bytes));
    }

    function _strip(bytes memory data) internal pure returns (bytes memory out) {
        out = new bytes(data.length - 4);
        for (uint256 i; i < out.length; ++i) out[i] = data[i + 4];
    }

    function _deliver(address bridge, address receiver, bytes memory delivered) internal {
        vm.prank(bridge);
        (bool ok, bytes memory ret) = receiver.call(delivered);
        if (!ok) {
            assembly { revert(add(ret, 32), mload(ret)) }
        }
    }

    /// @dev Pre: old holds exactly `amount` (== the committed restore parameter), is unpaused, new is empty.
    function _pre(address oldD, address newD, uint256 amount) internal view {
        address olas = ITargetDispenserL2(oldD).olas();
        assertEq(IERC20(olas).balanceOf(oldD), amount, "old live balance != committed restore amount");
        assertTrue(ITargetDispenserL2(oldD).paused() != 2, "old already paused");
        assertEq(IERC20(olas).balanceOf(newD), 0, "new dispenser not empty pre-migration");
    }

    /// @dev Post: old paused + emptied, new holds `amount`; withheld set (synced to dust, or armed on Gnosis).
    function _post(address oldD, address newD, uint256 amount, bool gnosis) internal view {
        address olas = ITargetDispenserL2(oldD).olas();
        assertEq(ITargetDispenserL2(oldD).paused(), 2, "old not paused");
        assertEq(IERC20(olas).balanceOf(oldD), 0, "old not emptied by migrate");
        assertEq(IERC20(olas).balanceOf(newD), amount, "new did not receive the migrated balance");
        if (gnosis) {
            assertEq(ITargetDispenserL2(newD).withheldAmount(), amount, "gnosis withheld not armed to amount");
            assertTrue(ITargetDispenserL2(newD).syncPending(), "gnosis sync not armed");
        } else {
            // syncWithheldAmount reports `amount` to L1 and leaves only sub-decimal dust locally.
            assertLt(ITargetDispenserL2(newD).withheldAmount(), 1e12, "withheld not synced down to dust");
        }
    }
}

contract Proposal19PolygonLeg is Proposal19LegBase {
    address constant FX_CHILD = 0x8397259c983751DAf40400790063935a11afa28a;
    function setUp() public { vm.createSelectFork(vm.envOr("POLYGON_RPC", string("https://polygon-bor-rpc.publicnode.com"))); }
    function test_polygon() public {
        (address l1, address rcv, bytes memory d) = _leg(0);
        assertEq(l1, FX_ROOT, "wrong L1"); assertEq(rcv, FX_TUNNEL_L2, "wrong receiver");
        _pre(POLYGON_OLD, POLYGON_NEW, POLYGON_BAL);
        _deliver(FX_CHILD, rcv, d);
        _post(POLYGON_OLD, POLYGON_NEW, POLYGON_BAL, false);
    }
}

contract Proposal19GnosisLeg is Proposal19LegBase {
    address constant AMB_HOME = 0x75Df5AF045d91108662D8080fD1FEFAd6aA0bb59;
    function setUp() public { vm.createSelectFork(vm.envOr("GNOSIS_RPC", string("https://rpc.gnosischain.com"))); }
    function test_gnosis() public {
        (address l1, address rcv, bytes memory d) = _leg(1);
        assertEq(l1, AMB_FOREIGN, "wrong L1"); assertEq(rcv, GNOSIS_MEDIATOR_L2, "wrong receiver");
        _pre(GNOSIS_OLD, GNOSIS_NEW, GNOSIS_BAL);
        vm.mockCall(AMB_HOME, abi.encodeWithSignature("messageSender()"), abi.encode(TIMELOCK));
        _deliver(AMB_HOME, rcv, d);
        _post(GNOSIS_OLD, GNOSIS_NEW, GNOSIS_BAL, true);
    }
}

abstract contract Proposal19OpLeg is Proposal19LegBase {
    address constant L2_MESSENGER = 0x4200000000000000000000000000000000000007;
    function _op(uint256 i, address expL1, address expRcv, address oldD, address newD, uint256 amt) internal {
        (address l1, address rcv, bytes memory d) = _leg(i);
        assertEq(l1, expL1, "wrong L1"); assertEq(rcv, expRcv, "wrong receiver");
        _pre(oldD, newD, amt);
        vm.mockCall(L2_MESSENGER, abi.encodeWithSignature("xDomainMessageSender()"), abi.encode(TIMELOCK));
        _deliver(L2_MESSENGER, rcv, d);
        _post(oldD, newD, amt, false);
    }
}

contract Proposal19OptimismLeg is Proposal19OpLeg {
    function setUp() public { vm.createSelectFork(vm.envOr("OPTIMISM_RPC", string("https://mainnet.optimism.io"))); }
    function test_optimism() public { _op(2, OPTIMISM_L1CDM, OPTIMISM_MESSENGER_L2, OPTIMISM_OLD, OPTIMISM_NEW, OPTIMISM_BAL); }
}
contract Proposal19BaseLeg is Proposal19OpLeg {
    function setUp() public { vm.createSelectFork(vm.envOr("BASE_RPC", string("https://mainnet.base.org"))); }
    function test_base() public { _op(3, BASE_L1CDM, BASE_MESSENGER_L2, BASE_OLD, BASE_NEW, BASE_BAL); }
}
contract Proposal19CeloLeg is Proposal19OpLeg {
    function setUp() public { vm.createSelectFork(vm.envOr("CELO_RPC", string("https://forno.celo.org"))); }
    function test_celo() public { _op(4, CELO_L1CDM, CELO_MESSENGER_L2, CELO_OLD, CELO_NEW, CELO_BAL); }
}
contract Proposal19ModeLeg is Proposal19OpLeg {
    function setUp() public { vm.createSelectFork(vm.envOr("MODE_RPC", string("https://mainnet.mode.network"))); }
    function test_mode() public { _op(5, MODE_L1CDM, MODE_MESSENGER_L2, MODE_OLD, MODE_NEW, MODE_BAL); }
}

contract Proposal19ArbitrumLeg is Proposal19LegBase {
    function setUp() public { vm.createSelectFork(vm.envOr("ARBITRUM_RPC", string("https://arb1.arbitrum.io/rpc"))); }

    /// @dev Delivers the first three tickets (pause, migrate, restore) in order, each as the aliased
    ///      Timelock calling the dispenser directly, and asserts the migration + restore end state.
    ///      The fourth ticket (syncWithheldAmount) is NOT delivered here: on Arbitrum the sync's L2->L1
    ///      message goes through the ArbSys precompile (0x64), which forge does not emulate on an
    ///      Arbitrum fork. The sync call is the same syncWithheldAmount exercised on the OP-stack legs;
    ///      what is Arbitrum-specific (the ArbSys send) is validated operationally on redemption.
    function test_arbitrum_migrate_and_restore() public {
        _pre(ARBITRUM_OLD, ARBITRUM_NEW, ARBITRUM_BAL);
        for (uint256 i = 6; i <= 8; ++i) {
            (address to, bytes memory data) = _arb(i);
            vm.prank(TIMELOCK_ARBITRUM_ALIAS);
            (bool ok, bytes memory ret) = to.call(data);
            if (!ok) { assembly { revert(add(ret, 32), mload(ret)) } }
        }
        address olas = ITargetDispenserL2(ARBITRUM_OLD).olas();
        assertEq(ITargetDispenserL2(ARBITRUM_OLD).paused(), 2, "old not paused");
        assertEq(IERC20(olas).balanceOf(ARBITRUM_OLD), 0, "old not emptied by migrate");
        assertEq(IERC20(olas).balanceOf(ARBITRUM_NEW), ARBITRUM_BAL, "new did not receive the migrated balance");
        assertEq(ITargetDispenserL2(ARBITRUM_NEW).withheldAmount(), ARBITRUM_BAL, "restore did not set withheldAmount");

        // The fourth ticket is still the standard sync call, verified structurally.
        (address to9, bytes memory data9) = _arb(9);
        assertEq(to9, ARBITRUM_NEW, "ticket 9 wrong target");
        assertEq(bytes4(data9), bytes4(keccak256("syncWithheldAmount(bytes)")), "ticket 9 not syncWithheldAmount");
    }
}

interface IWToken {
    function balanceOf(address a) external view returns (uint256);
    function totalSupply() external view returns (uint256);
}

/// @dev Robinhood is an Orbit chain handled exactly like Arbitrum (aliased-Timelock-owned, retryable).
///      Delivers tickets 10-12 (pause/migrate/restore) in order and checks ticket 13 structurally; the
///      sync's L2->L1 message uses the ArbSys precompile, not emulated on an Orbit fork.
contract Proposal19RobinhoodLeg is Proposal19LegBase {
    function setUp() public { vm.createSelectFork(vm.envOr("ROBINHOOD_RPC", string("https://rpc.mainnet.chain.robinhood.com"))); }
    function test_robinhood_migrate_and_restore() public {
        _pre(ROBINHOOD_OLD, ROBINHOOD_NEW, ROBINHOOD_BAL);
        for (uint256 i = 10; i <= 12; ++i) {
            (address to, bytes memory data) = _arb(i);
            vm.prank(TIMELOCK_ARBITRUM_ALIAS);
            (bool ok, bytes memory ret) = to.call(data);
            if (!ok) { assembly { revert(add(ret, 32), mload(ret)) } }
        }
        address olas = ITargetDispenserL2(ROBINHOOD_OLD).olas();
        assertEq(ITargetDispenserL2(ROBINHOOD_OLD).paused(), 2, "old not paused");
        assertEq(IERC20(olas).balanceOf(ROBINHOOD_OLD), 0, "old not emptied");
        assertEq(IERC20(olas).balanceOf(ROBINHOOD_NEW), ROBINHOOD_BAL, "new did not receive balance");
        assertEq(ITargetDispenserL2(ROBINHOOD_NEW).withheldAmount(), ROBINHOOD_BAL, "restore did not set withheldAmount");
        (address to13, bytes memory data13) = _arb(13);
        assertEq(to13, ROBINHOOD_NEW, "ticket 13 wrong target");
        assertEq(bytes4(data13), bytes4(keccak256("syncWithheldAmount(bytes)")), "ticket 13 not sync");
    }
}

/// @dev Legacy Celo recovery (entry 14): forks Celo and delivers the builder's bridged batch from the
///      OP-stack messenger predeploy (source governor mocked to the Timelock). Asserts the legacy
///      dispenser is paused and emptied, and the wrapped OLAS is burned off Celo by the Wormhole
///      transfer (the mediator keeps only sub-1e10 truncation dust, and whOLAS totalSupply drops).
contract Proposal19CeloLegacyLeg is Proposal19LegBase {
    address constant L2_MESSENGER = 0x4200000000000000000000000000000000000007;
    function setUp() public { vm.createSelectFork(vm.envOr("CELO_RPC", string("https://forno.celo.org")), vm.envOr("CELO_FORK_BLOCK", uint256(84130782))); }
    function test_celoLegacy_bridge_and_burn() public {
        (address l1, address rcv, bytes memory d) = _leg(14);
        assertEq(l1, CELO_L1CDM, "wrong L1"); assertEq(rcv, CELO_MESSENGER_L2, "wrong receiver");
        uint256 supplyBefore = IWToken(CELO_WHOLAS).totalSupply();
        assertEq(IWToken(CELO_WHOLAS).balanceOf(CELO_LEGACY_DISPENSER), CELO_LEGACY_BAL, "legacy live balance != committed amount");
        assertTrue(ITargetDispenserL2(CELO_LEGACY_DISPENSER).paused() != 2, "legacy already paused");

        vm.mockCall(L2_MESSENGER, abi.encodeWithSignature("xDomainMessageSender()"), abi.encode(TIMELOCK));
        _deliver(L2_MESSENGER, rcv, d);

        assertEq(ITargetDispenserL2(CELO_LEGACY_DISPENSER).paused(), 2, "legacy not paused");
        assertEq(IWToken(CELO_WHOLAS).balanceOf(CELO_LEGACY_DISPENSER), 0, "legacy not emptied");
        assertLt(IWToken(CELO_WHOLAS).balanceOf(CELO_MESSENGER_L2), 1e10, "mediator holds more than truncation dust");
        assertLe(supplyBefore - IWToken(CELO_WHOLAS).totalSupply(), CELO_LEGACY_BAL, "burned more than migrated");
        assertGt(supplyBefore - IWToken(CELO_WHOLAS).totalSupply(), CELO_LEGACY_BAL - 1e10, "wrapped OLAS not burned off Celo");
    }
}

/// @dev #5 — retryable ordering safety. On Arbitrum/Robinhood the four tickets have no cross-ticket
///      ordering guarantee, so prove the destination enforces the only hard dependency itself: migrate
///      reverts unless pause has already landed. Delivering ticket 7 (migrate) before ticket 6 (pause)
///      MUST revert, so an out-of-order auto-redeem cannot move funds — it buffers for ordered redemption.
contract Proposal19ArbitrumOrdering is Proposal19LegBase {
    function setUp() public { vm.createSelectFork(vm.envOr("ARBITRUM_RPC", string("https://arb1.arbitrum.io/rpc"))); }
    function test_migrate_before_pause_reverts() public {
        (address to, bytes memory data) = _arb(7); // migrate, with pause (ticket 6) NOT delivered
        vm.prank(TIMELOCK_ARBITRUM_ALIAS);
        (bool ok,) = to.call(data);
        assertFalse(ok, "migrate must revert when the old dispenser is not yet paused");
        // funds untouched
        assertEq(IERC20(ITargetDispenserL2(ARBITRUM_OLD).olas()).balanceOf(ARBITRUM_OLD), ARBITRUM_BAL, "balance moved out of order");
    }

    /// @dev The reported hazard: restore (ticket 8) BEFORE migrate (ticket 7). restore has no on-chain
    ///      guard, so it succeeds and sets the NEW dispenser's withheldAmount while the new dispenser still
    ///      holds ZERO balance — a later sync would report an L1 credit not yet backed by the new side. There
    ///      is no contract-level ordering guard, so the safe dependency is OPERATIONAL: the operator must
    ///      confirm migrate landed (new holds the balance) before redeeming restore and then sync.
    function test_restore_before_migrate_is_unbacked() public {
        address olas = ITargetDispenserL2(ARBITRUM_NEW).olas();
        assertEq(IERC20(olas).balanceOf(ARBITRUM_NEW), 0, "new dispenser should start empty");
        (address to, bytes memory data) = _arb(8); // restore, with migrate (ticket 7) NOT delivered
        vm.prank(TIMELOCK_ARBITRUM_ALIAS);
        (bool ok,) = to.call(data);
        assertTrue(ok, "restore is unguarded and succeeds out of order");
        assertEq(ITargetDispenserL2(ARBITRUM_NEW).withheldAmount(), ARBITRUM_BAL, "restore set withheldAmount");
        // ...but no balance has migrated yet: the credit is unbacked until migrate runs -> redeem in order.
        assertEq(IERC20(olas).balanceOf(ARBITRUM_NEW), 0, "new dispenser still holds no migrated balance (the hazard)");
    }
}

/// @dev #3 — real Polygon delivery budget. The FxPortal StateReceiver forwards ~160,000 gas. Measured on a
///      COLD fork (no storage warming), the 4-call batch costs ~172k on the mediator path alone — before the
///      StateReceiver/FxChild overhead on top — so the FIRST delivery FAILS within 160k, and a permissionless
///      replay with more gas is a REQUIRED completion step (same as the proposal-1 Polygon leg). This test
///      asserts both: cold delivery exceeds the budget, and a full-gas delivery (the replay) completes.
contract Proposal19PolygonGasBudget is Proposal19LegBase {
    address constant FX_CHILD = 0x8397259c983751DAf40400790063935a11afa28a;
    uint256 constant STATE_RECEIVER_BUDGET = 160000;
    function setUp() public { vm.createSelectFork(vm.envOr("POLYGON_RPC", string("https://polygon-bor-rpc.publicnode.com"))); }
    function test_coldDelivery_exceeds_budget_replay_required() public {
        (, address rcv, bytes memory d) = _leg(0);
        // COLD: do not warm storage first. Measure the mediator-path gas.
        vm.prank(FX_CHILD);
        uint256 g0 = gasleft();
        (bool ok,) = rcv.call(d); // full gas == the permissionless replay
        uint256 used = g0 - gasleft();
        assertTrue(ok, "full-gas replay should complete the migration");
        assertGt(used, STATE_RECEIVER_BUDGET, "cold delivery unexpectedly fit 160k (mediator path alone)");
        _post(POLYGON_OLD, POLYGON_NEW, POLYGON_BAL, false); // the replay applied the migration
    }
}

interface IBurner { function burn() external; function olas() external view returns (address); }

/// @dev #3 (Ethereum side) — rehearses the second half of the legacy-Celo bridge-and-burn: once the Wormhole
///      VAA is relayed on Ethereum (completeTransfer), the Wormhole token bridge RELEASES canonical OLAS from
///      its locked custody to the recipient, the OLAS Burner. Burner.burn() then reduces totalSupply.
///
///      MOCKING BOUNDARY: completeTransfer requires a guardian-signed VAA that cannot be produced in a fork,
///      so the release is modelled by moving the released amount of canonical OLAS to the Burner (the Wormhole
///      ETH bridge holds > 2.1M OLAS of backing, confirmed, so the real release is funded). The test then
///      exercises the real, permissionless Burner.burn() and asserts the supply reduction.
contract Proposal19CeloBurnEth is Proposal19LegBase {
    address constant OLAS_ETH = 0x0001A500A6B18995B03f44bb040A5fFc28E45CB0;
    address constant WORMHOLE_ETH_BRIDGE = 0x3ee18B2214AFF97000D974cf647E7C347E8fa585;
    function setUp() public { vm.createSelectFork(vm.envString("ETH_RPC_URL")); }
    function test_burner_reduces_supply() public {
        assertEq(IBurner(OLAS_BURNER_ETH).olas(), OLAS_ETH, "burner olas mismatch");
        // backing is real: Wormhole ETH bridge holds >= the amount to release
        assertGe(IERC20(OLAS_ETH).balanceOf(WORMHOLE_ETH_BRIDGE), CELO_LEGACY_BAL, "insufficient Wormhole backing");

        // model completeTransfer: release canonical OLAS from Wormhole custody to the Burner (the Burner is a
        // shared sink, so it may already hold a pending balance that burn() sweeps together with ours).
        uint256 preBurner = IERC20(OLAS_ETH).balanceOf(OLAS_BURNER_ETH);
        uint256 supplyBefore = IERC20(OLAS_ETH).totalSupply();
        vm.prank(WORMHOLE_ETH_BRIDGE);
        IERC20(OLAS_ETH).transfer(OLAS_BURNER_ETH, CELO_LEGACY_BAL);
        assertEq(IERC20(OLAS_ETH).balanceOf(OLAS_BURNER_ETH), preBurner + CELO_LEGACY_BAL, "burner did not receive OLAS");

        // permissionless burn — burns the Burner's whole balance
        IBurner(OLAS_BURNER_ETH).burn();
        assertEq(IERC20(OLAS_ETH).balanceOf(OLAS_BURNER_ETH), 0, "burner not emptied");
        assertEq(supplyBefore - IERC20(OLAS_ETH).totalSupply(), preBurner + CELO_LEGACY_BAL, "totalSupply not reduced by the burned amount (incl. the migrated legacy OLAS)");
    }
}
