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
///      through the governance mediator (see Proposal20LegBase — so owner()==mediator and the bridged gas
///      limit are both asserted), then checks the legacy implementation flips whitelisted (true) ->
///      removed (false) WHILE the implementations whitelist check stays enforced (implementationsCheck
///      remains true — the trailing setCheck=true). Removing an implementation only affects validation of
///      NEW staking-instance deployments; already-deployed instances are unaffected.
///
///      Forks at latest against a public RPC by default (override with GNOSIS_RPC_URL / BASE_RPC_URL), so
///      a missing RPC fails loudly rather than reading as a pass. The block numbers of the recorded PASS
///      runs are in TEST_RECORD.md. Run:
///        GNOSIS_RPC_URL=<rpc> BASE_RPC_URL=<rpc> forge test --match-contract Proposal20VerifierLegs -vv
contract Proposal20VerifierLegs is Proposal20LegBase {
    function _verifierLeg(uint256 entry, address verifier, address impl) internal {
        // pre: the legacy implementation is whitelisted and the check is enforced
        assertTrue(IVerifier(verifier).mapImplementations(impl), "impl not whitelisted pre-exec");
        assertTrue(IVerifier(verifier).implementationsCheck(), "check not enforced pre-exec");

        address[] memory owned = new address[](1);
        owned[0] = verifier;
        _deliver(entry, owned);

        // post: the legacy implementation is removed AND the check REMAINS enforced
        assertFalse(IVerifier(verifier).mapImplementations(impl), "impl not removed post-exec");
        assertTrue(IVerifier(verifier).implementationsCheck(), "check must remain enforced post-exec");
        console2.log("OK verifier leg:", verifier);
    }

    function test_gnosis_verifier() external {
        vm.createSelectFork(vm.envOr("GNOSIS_RPC_URL", string("https://rpc.gnosischain.com")));
        _verifierLeg(7, 0x1D59DadE4FAeA7771eC7221420012d413175404C, 0x9fFC6B45568Dfb1A6a0d9577c6985B4B7cD46701);
    }

    function test_base_verifier() external {
        vm.createSelectFork(vm.envOr("BASE_RPC_URL", string("https://mainnet.base.org")));
        _verifierLeg(8, 0x10c5525F77F13b28f42c5626240c001c2D57CAd4, 0x64003846B67D66AfdFb03325fa4292b76FCF182F);
    }
}
