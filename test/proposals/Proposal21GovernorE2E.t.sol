// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test, console2} from "forge-std/Test.sol";
import {Proposal21} from "../../scripts/proposals/proposal_21/Proposal21.s.sol";

interface IGovernor {
    function propose(address[] memory, uint256[] memory, bytes[] memory, string memory) external returns (uint256);
    function castVote(uint256, uint8) external returns (uint256);
    function queue(address[] memory, uint256[] memory, bytes[] memory, bytes32) external returns (uint256);
    function execute(address[] memory, uint256[] memory, bytes[] memory, bytes32) external payable returns (uint256);
    function state(uint256) external view returns (uint8);
    function votingDelay() external view returns (uint256);
    function votingPeriod() external view returns (uint256);
    function proposalEta(uint256) external view returns (uint256);
}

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

/// @dev Full propose -> vote -> queue -> execute through the real live GovernorOLAS + Timelock
///      (checklist §4: "fork-simulate the whole execute() end to end"). Asserts the on-chain
///      proposalId equals the committed id, the proposal reaches Executed, and the Timelock spends
///      exactly sum(values) (the three Arbitrum + Robinhood ticket values). Voting power is mocked
///      on wveOLAS so a fresh voter clears quorum; this is a flow/execution check, not a quorum test.
///      Run: ETH_RPC_URL=<mainnet rpc> forge test --match-contract Proposal21GovernorE2E -vv
contract Proposal21GovernorE2E is Test {
    address internal constant NEW_GOV = 0x060D0CBdDFb0498d610E2EF55C01516B5B1251E6; // live GovernorOLAS
    address internal constant WVEOLAS = 0x4039B809E0C0Ad04F6Fc880193366b251dDf4B40;
    address internal constant TIMELOCK = 0x3C1fF68f5aa342D296d4DEe4Bb1cACCA912D95fE;
    address internal constant EOA = 0xEB2A22b27C7Ad5eeE424Fd90b376c745E60f914E;
    bytes32 internal constant EXPECTED_ID = 0x2f956cbd2d740bb4b187563a5e225b54253d8113d333946f05b01cc806d881ec;
    address internal constant VOTE_WEIGHTING = 0xe8748e2CE2a4621425499bd26Aa8EF95Cf0C0730;
    // EIP-7825 per-transaction gas cap
    uint256 internal constant TX_GAS_CAP = 16_777_216;
    uint8 internal constant SUCCEEDED = 4;
    uint8 internal constant EXECUTED = 7;
    // storage, to stay within the stack limit
    uint256 internal proposeGas;
    uint256 internal executeGas;

    function _mockVotes() internal {
        vm.mockCall(
            WVEOLAS, abi.encodeWithSelector(bytes4(keccak256("getPastVotes(address,uint256)"))), abi.encode(uint256(1e28))
        );
        vm.mockCall(
            WVEOLAS, abi.encodeWithSelector(bytes4(keccak256("getVotes(address,uint256)"))), abi.encode(uint256(1e28))
        );
        vm.mockCall(
            WVEOLAS, abi.encodeWithSelector(bytes4(keccak256("getPastTotalSupply(uint256)"))), abi.encode(uint256(1e24))
        );
    }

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

    function test_governorExecuteEndToEnd() public {
        uint256 blk = vm.envOr("ETH_FORK_BLOCK", uint256(0));
        if (blk == 0) vm.createSelectFork(vm.envString("ETH_RPC_URL"));
        else vm.createSelectFork(vm.envString("ETH_RPC_URL"), blk);
        Proposal21 p = new Proposal21();
        _mockVotes();

        (address[] memory targets, uint256[] memory values, bytes[] memory calldatas, string memory description) =
            p.buildProposal();
        bytes32 dh = keccak256(bytes(description));
        uint256 total;
        for (uint256 i; i < values.length; ++i) total += values[i];

        // The id the DAO will vote on must equal the committed id (on-chain hashProposal == builder).
        assertEq(keccak256(abi.encode(targets, values, calldatas, dh)), EXPECTED_ID, "recomputed id != committed");

        // Deployer EOA funds the Timelock with exactly the retryable total before execution.
        vm.deal(EOA, total + 1 ether);
        vm.prank(EOA);
        (bool funded,) = TIMELOCK.call{value: total}("");
        assertTrue(funded, "EOA could not fund Timelock");

        IGovernor gov = IGovernor(NEW_GOV);
        address proposer = makeAddr("proposer");
        address voter = makeAddr("voter");

        vm.prank(proposer);
        proposeGas = gasleft();
        uint256 id = gov.propose(targets, values, calldatas, description);
        proposeGas -= gasleft();
        assertEq(id, uint256(EXPECTED_ID), "GovernorOLAS id != committed");

        vm.roll(block.number + gov.votingDelay() + 1);
        vm.prank(voter);
        gov.castVote(id, 1);
        vm.roll(block.number + gov.votingPeriod() + 1);
        assertEq(gov.state(id), SUCCEEDED, "not Succeeded");

        gov.queue(targets, values, calldatas, dh);
        uint256 eta = gov.proposalEta(id);
        if (eta >= block.timestamp) vm.warp(eta + 1);

        uint256 beforeBal = TIMELOCK.balance;
        executeGas = gasleft();
        gov.execute(targets, values, calldatas, dh);
        executeGas -= gasleft();
        assertEq(gov.state(id), EXECUTED, "not Executed");
        assertEq(beforeBal - TIMELOCK.balance, total, "Timelock spent != sum(values)");
        _assertL1(p);
        // 1M headroom covers the base cost, calldata and a Safe wrapper.
        assertLt(proposeGas + 1_000_000, TX_GAS_CAP, "propose too large for one transaction");
        assertLt(executeGas + 1_000_000, TX_GAS_CAP, "execute too large for one transaction");
        console2.log("propose gas, execute gas:", proposeGas, executeGas);

        console2.log("Proposal 21 full Governor execute() end-to-end: EXECUTED; Timelock spent (wei):", total);
    }
}
