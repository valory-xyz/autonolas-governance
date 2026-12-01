// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test, console2} from "forge-std/Test.sol";
import {Proposal19} from "../../scripts/proposals/proposal_19/Proposal19.s.sol";

/// @dev Forks Ethereum mainnet and executes all fifteen proposal entries directly as the Timelock,
///      asserting none reverts and the Timelock spends exactly sum(values) on the eight Arbitrum +
///      Robinhood retryable tickets. This covers the L1 dispatch side (the bridge entrypoints accept the
///      messages and the Inbox accepts the funded tickets); each chain's DESTINATION effect
///      (mediator unpacks -> pause/migrate/restore/sync) is covered by the per-leg L2 tests.
/// Run: cd <repo> && ETH_RPC_URL=<rpc> forge test --match-contract Proposal19ForkL1 -vv
contract Proposal19ForkL1 is Test {
    address constant TIMELOCK = 0x3C1fF68f5aa342D296d4DEe4Bb1cACCA912D95fE;
    uint256 constant ETH_FORK_BLOCK = 26500400;

    Proposal19 p;

    function setUp() public {
        vm.createSelectFork(vm.envString("ETH_RPC_URL"), vm.envOr("ETH_FORK_BLOCK", ETH_FORK_BLOCK));
        p = new Proposal19();
    }

    function test_execute_L1() public {
        (address[] memory t, uint256[] memory v, bytes[] memory c,) = p.buildProposal();

        uint256 total;
        for (uint256 i; i < v.length; ++i) total += v[i];
        assertEq(total, 840000000000000, "unexpected total value");

        // Fund the Timelock with exactly sum(values); it pays for the eight Arbitrum + Robinhood tickets.
        vm.deal(TIMELOCK, total);
        uint256 before = TIMELOCK.balance;

        vm.startPrank(TIMELOCK);
        for (uint256 i; i < t.length; ++i) {
            (bool ok,) = t[i].call{value: v[i]}(c[i]);
            assertTrue(ok, "proposal entry reverted on L1 dispatch");
        }
        vm.stopPrank();

        // The only ETH leaving the Timelock is the eight Arbitrum + Robinhood ticket values.
        assertEq(before - TIMELOCK.balance, total, "Timelock spent != sum(values)");
    }
}
