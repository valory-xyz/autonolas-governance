// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test, console2} from "forge-std/Test.sol";
import {Proposal21} from "../../scripts/proposals/proposal_21/Proposal21.s.sol";

interface IVoteWeighting {
    function mapNomineeIds(bytes32) external view returns (uint256);
    function mapRemovedNominees(bytes32) external view returns (uint256);
    function getNumNominees() external view returns (uint256);
}

interface IStakingFactory {
    function mapInstanceParams(address) external view returns (address, address, bool);
}

interface IStakingVerifier {
    function minStakingDepositLimit() external view returns (uint256);
    function timeForEmissionsLimit() external view returns (uint256);
    function numServicesLimit() external view returns (uint256);
    function apyLimit() external view returns (uint256);
}

interface ITokenomics {
    function checkpoint() external returns (bool);
    function epochCounter() external view returns (uint32);
    function mapEpochStakingPoints(uint256) external view returns (uint96, uint96, uint16, uint8);
}

/// @dev Forks Ethereum mainnet, executes the thirteen entries directly as the Timelock and asserts the L1 end
///      state, that exactly sum(values) is spent, and that the staking parameters apply from the next epoch.
/// Run: ETH_RPC_URL=<rpc> forge test --match-contract Proposal21ForkL1 -vv   (ETH_FORK_BLOCK pins the block)
contract Proposal21ForkL1 is Test {
    address internal constant TIMELOCK = 0x3C1fF68f5aa342D296d4DEe4Bb1cACCA912D95fE;
    address internal constant VOTE_WEIGHTING = 0xe8748e2CE2a4621425499bd26Aa8EF95Cf0C0730;
    address internal constant TOKENOMICS = 0xc096362fa6f4A4B1a9ea68b1043416f3381ce300; // gitleaks:allow - public TokenomicsProxy address, not a secret

    function _assertL1(Proposal21 p) internal view {
        bytes32 h = keccak256(abi.encode(bytes32(uint256(uint160(0x98B92A0ef4967CBcD7cA6fffFF0A605dC48720A8))), uint256(8453)));
        assertEq(IVoteWeighting(VOTE_WEIGHTING).mapNomineeIds(h), 0, "nominee still active");
        assertGt(IVoteWeighting(VOTE_WEIGHTING).mapRemovedNominees(h), 0, "nominee not marked removed");
        address[] memory a = p.instances(1);
        for (uint256 i; i < a.length; ++i) {
            (,, bool enabled) = IStakingFactory(p.stakingFactory(1)).mapInstanceParams(a[i]);
            assertFalse(enabled, "listed contract still enabled");
        }
        IStakingVerifier v = IStakingVerifier(p.stakingVerifier(1));
        assertEq(v.minStakingDepositLimit(), 5000 ether);
        assertEq(v.timeForEmissionsLimit(), 2592000);
        assertEq(v.numServicesLimit(), 44);
        assertEq(v.apyLimit(), 0.101 ether);
    }

    function test_execute_L1() public {
        uint256 blk = vm.envOr("ETH_FORK_BLOCK", uint256(0));
        if (blk == 0) vm.createSelectFork(vm.envString("ETH_RPC_URL"));
        else vm.createSelectFork(vm.envString("ETH_RPC_URL"), blk);
        Proposal21 p = new Proposal21();
        (address[] memory t, uint256[] memory v, bytes[] memory c,) = p.buildProposal();
        uint256 total;
        for (uint256 i; i < v.length; ++i) total += v[i];
        assertEq(total, 0.000345 ether, "unexpected total value");
        vm.deal(TIMELOCK, total);

        uint256 epoch = ITokenomics(TOKENOMICS).epochCounter();
        uint256 numNominees = IVoteWeighting(VOTE_WEIGHTING).getNumNominees();

        vm.startPrank(TIMELOCK);
        for (uint256 i; i < t.length; ++i) {
            (bool ok,) = t[i].call{value: v[i]}(c[i]);
            assertTrue(ok, "proposal entry reverted");
        }
        vm.stopPrank();

        assertEq(TIMELOCK.balance, 0, "spent != sum(values)");
        assertEq(IVoteWeighting(VOTE_WEIGHTING).getNumNominees(), numNominees - 1, "other nominees affected");
        _assertL1(p);

        // The current epoch keeps its parameters; the next one carries the new ones.
        vm.warp(block.timestamp + 15 days);
        assertTrue(ITokenomics(TOKENOMICS).checkpoint(), "checkpoint failed");
        (, uint96 maxNow, uint16 minNow,) = ITokenomics(TOKENOMICS).mapEpochStakingPoints(epoch);
        (, uint96 maxNext, uint16 minNext,) = ITokenomics(TOKENOMICS).mapEpochStakingPoints(epoch + 1);
        assertEq(maxNow, 60000 ether);
        assertEq(minNow, 50);
        assertEq(maxNext, 2000 ether);
        assertEq(minNext, 50);
        console2.log("fork block, epoch:", block.number, epoch);
    }
}
