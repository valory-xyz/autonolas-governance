// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test, console2} from "forge-std/Test.sol";
import {Proposal19} from "../../scripts/proposals/proposal_19/Proposal19.s.sol";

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

/// @dev Full propose -> vote -> queue -> execute through the real live GovernorOLAS + Timelock
///      (checklist §4: "fork-simulate the whole execute() end to end"). Asserts the on-chain
///      proposalId equals the committed id, the proposal reaches Executed, and the Timelock spends
///      exactly sum(values) (the eight Arbitrum + Robinhood ticket values). Voting power is mocked
///      on wveOLAS so a fresh voter clears quorum; this is a flow/execution check, not a quorum test.
///      Run: ETH_RPC_URL=<mainnet rpc> forge test --match-contract Proposal19GovernorE2E -vv
contract Proposal19GovernorE2E is Test {
    address internal constant NEW_GOV = 0x060D0CBdDFb0498d610E2EF55C01516B5B1251E6; // live GovernorOLAS
    address internal constant WVEOLAS = 0x4039B809E0C0Ad04F6Fc880193366b251dDf4B40;
    address internal constant TIMELOCK = 0x3C1fF68f5aa342D296d4DEe4Bb1cACCA912D95fE;
    address internal constant EOA = 0xEB2A22b27C7Ad5eeE424Fd90b376c745E60f914E;
    bytes32 internal constant EXPECTED_ID = 0x006f17141b26704ccdddd3440dfbbe160a9d6f20330c113932676be4d2114647;
    uint8 internal constant SUCCEEDED = 4;
    uint8 internal constant EXECUTED = 7;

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

    function test_governorExecuteEndToEnd() public {
        vm.createSelectFork(vm.envString("ETH_RPC_URL"));
        Proposal19 p = new Proposal19();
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
        uint256 id = gov.propose(targets, values, calldatas, description);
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
        gov.execute(targets, values, calldatas, dh);
        assertEq(gov.state(id), EXECUTED, "not Executed");
        assertEq(beforeBal - TIMELOCK.balance, total, "Timelock spent != sum(values)");

        console2.log("Proposal 19 full Governor execute() end-to-end: EXECUTED; Timelock spent (wei):", total);
    }
}
