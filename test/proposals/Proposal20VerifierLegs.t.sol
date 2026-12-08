// SPDX-License-Identifier: MIT
pragma solidity ^0.8.25;

import {Test, console2} from "forge-std/Test.sol";
import {Proposal20} from "../../scripts/proposals/proposal_20/Proposal20.s.sol";

interface IVerifier {
    function owner() external view returns (address);
    function mapImplementations(address) external view returns (bool);
    function implementationsCheck() external view returns (bool);
}

/// @dev Destination-leg proof for the two cross-chain StakingVerifier retirement legs (Gnosis, Base).
///      For each chain, fork it, take the exact inner verifier calldata the proposal bridges
///      (Proposal20.callsXxxVerifier()[0]), execute it AS the verifier owner (the governance mediator
///      the bridge delivers through), and assert the legacy implementation flips from whitelisted
///      (true) to removed (false) WHILE the implementations whitelist check stays enforced
///      (implementationsCheck remains true — the trailing setCheck=true). The bridge wrapper
///      (packAll/processMessageFromForeign/sendMessage) is byte-identical to the NVM legs and to
///      proposal 17's already-executed legs; this test covers the L2-side effect of the inner call.
/// Run per chain with its RPC, e.g.:
///   GNOSIS_RPC_URL=<rpc> forge test --match-test test_gnosis_verifier -vv
contract Proposal20VerifierLegs is Test {
    Proposal20 p;
    function setUp() public { p = new Proposal20(); }

    function _run(string memory rpcVar, Proposal20.Call[] memory cs, address impl) internal {
        string memory rpc = vm.envOr(rpcVar, string(""));
        if (bytes(rpc).length == 0) { console2.log("SKIP (no RPC):", rpcVar); return; }
        vm.createSelectFork(rpc);
        address verifier = cs[0].target;
        address owner = IVerifier(verifier).owner();
        // pre: the legacy implementation is whitelisted and the check is enforced
        assertTrue(IVerifier(verifier).mapImplementations(impl), "impl not whitelisted pre-exec");
        assertTrue(IVerifier(verifier).implementationsCheck(), "check not enforced pre-exec");
        // deliver the exact inner call as the mediator/owner
        vm.prank(owner);
        (bool ok,) = verifier.call(cs[0].data);
        assertTrue(ok, "setImplementationsStatuses reverted");
        // post: the legacy implementation is removed AND the check REMAINS enforced
        assertFalse(IVerifier(verifier).mapImplementations(impl), "impl not removed post-exec");
        assertTrue(IVerifier(verifier).implementationsCheck(), "check must remain enforced post-exec");
        console2.log("OK verifier leg:", verifier);
    }

    function test_gnosis_verifier() external {
        _run("GNOSIS_RPC_URL", p.callsGnosisVerifier(), 0x9fFC6B45568Dfb1A6a0d9577c6985B4B7cD46701);
    }
    function test_base_verifier() external {
        _run("BASE_RPC_URL", p.callsBaseVerifier(), 0x64003846B67D66AfdFb03325fa4292b76FCF182F);
    }
}
