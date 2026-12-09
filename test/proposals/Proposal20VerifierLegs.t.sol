// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {console2} from "forge-std/Test.sol";
import {Proposal20LegBase} from "./Proposal20LegBase.sol";

interface IVerifier {
    function mapImplementations(address) external view returns (bool);
    function implementationsCheck() external view returns (bool);
}

/// @dev Destination-leg proof for the two bridged legacy-StakingToken implementation retirements
///      (entries 7–8: Gnosis, Base). Each test forks the chain and reproduces the REAL bridge delivery
///      through the governance mediator (see Proposal20LegBase — so the L1 entrypoint, owner()==mediator
///      and the bridged gas limit are all asserted), then checks the legacy implementation flips
///      whitelisted (true) -> removed (false) WHILE the implementations whitelist check stays enforced
///      (implementationsCheck remains true — the trailing setCheck=true). Removing an implementation only
///      affects validation of NEW staking-instance deployments; already-deployed instances are unaffected.
///
///      Forks are PINNED to the pre-execution blocks the recorded PASS was taken at (TEST_RECORD.md), so the
///      pre-state assertions stay valid after the proposal executes; override the RPC per chain. An archive
///      RPC is required for the pinned historical blocks. Run:
///        GNOSIS_RPC_URL=<archive> BASE_RPC_URL=<archive> forge test --match-contract Proposal20VerifierLegs -vv
contract Proposal20VerifierLegs is Proposal20LegBase {
    function _verifierLeg(uint256 entry, address expectedL1, address verifier, address impl) internal {
        // pre: the legacy implementation is whitelisted and the check is enforced
        assertTrue(IVerifier(verifier).mapImplementations(impl), "impl not whitelisted pre-exec");
        assertTrue(IVerifier(verifier).implementationsCheck(), "check not enforced pre-exec");

        address[] memory owned = new address[](1);
        owned[0] = verifier;
        _deliver(entry, expectedL1, owned);

        // post: the legacy implementation is removed AND the check REMAINS enforced
        assertFalse(IVerifier(verifier).mapImplementations(impl), "impl not removed post-exec");
        assertTrue(IVerifier(verifier).implementationsCheck(), "check must remain enforced post-exec");
        console2.log("OK verifier leg:", verifier);
    }

    function test_gnosis_verifier() external {
        vm.createSelectFork(vm.envOr("GNOSIS_RPC_URL", string("https://rpc.gnosischain.com")), uint256(49687930));
        _verifierLeg(
            7, AMB_FOREIGN, 0x1D59DadE4FAeA7771eC7221420012d413175404C, 0x9fFC6B45568Dfb1A6a0d9577c6985B4B7cD46701
        );
    }

    function test_base_verifier() external {
        vm.createSelectFork(vm.envOr("BASE_RPC_URL", string("https://mainnet.base.org")), uint256(67844545));
        _verifierLeg(
            8, BASE_L1CDM, 0x10c5525F77F13b28f42c5626240c001c2D57CAd4, 0x64003846B67D66AfdFb03325fa4292b76FCF182F
        );
    }
}
