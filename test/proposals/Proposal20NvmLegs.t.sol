// SPDX-License-Identifier: MIT
pragma solidity ^0.8.25;

import {Test, console2} from "forge-std/Test.sol";
import {Proposal20} from "../../scripts/proposals/proposal_20/Proposal20.s.sol";

interface IMkt {
    function owner() external view returns (address);
    function mapMechFactories(address) external view returns (bool);
}

/// @dev Destination-leg proof for the four cross-chain NVM retirement legs. For each chain, fork it,
///      take the exact inner marketplace calldata the proposal bridges (Proposal20.callsXxx()[0]),
///      execute it AS the marketplace owner (the governance mediator the bridge delivers through),
///      and assert every targeted factory flips from enabled (true) to disabled (false). The bridge
///      wrapper itself (packAll/processMessageFromForeign/sendMessageToChild/sendMessage) is byte-
///      identical to proposal 17's already-executed marketplace legs; this test covers the L2-side
///      effect of the inner call.
/// Run per chain with its RPC, e.g.:
///   GNOSIS_RPC_URL=<rpc> forge test --match-test test_gnosis -vv
contract Proposal20NvmLegs is Test {
    Proposal20 p;
    function setUp() public { p = new Proposal20(); }

    function _run(string memory rpcVar, Proposal20.Call[] memory cs, address[] memory factories) internal {
        string memory rpc = vm.envOr(rpcVar, string(""));
        if (bytes(rpc).length == 0) { console2.log("SKIP (no RPC):", rpcVar); return; }
        vm.createSelectFork(rpc);
        address mkt = cs[0].target;
        address owner = IMkt(mkt).owner();
        // pre: every targeted factory is enabled
        for (uint256 i; i < factories.length; ++i) {
            assertTrue(IMkt(mkt).mapMechFactories(factories[i]), "factory not enabled pre-exec");
        }
        // deliver the exact inner call as the mediator/owner
        vm.prank(owner);
        (bool ok,) = mkt.call(cs[0].data);
        assertTrue(ok, "setMechFactoryStatuses reverted");
        // post: every targeted factory is disabled
        for (uint256 i; i < factories.length; ++i) {
            assertFalse(IMkt(mkt).mapMechFactories(factories[i]), "factory not disabled post-exec");
        }
        console2.log("OK leg, marketplace:", mkt);
    }

    function _one(address a) internal pure returns (address[] memory f) { f = new address[](1); f[0] = a; }

    function test_gnosis() external {
        _run("GNOSIS_RPC_URL", p.callsGnosis(), _one(0x65fd74C29463afe08c879a3020323DD7DF02DA57));
    }
    function test_polygon() external {
        _run("POLYGON_RPC_URL", p.callsPolygon(), _one(0x43fB32f25dce34EB76c78C7A42C8F40F84BCD237));
    }
    function test_optimism() external {
        _run("OPTIMISM_RPC_URL", p.callsOptimism(), _one(0x02C26437B292D86c5F4F21bbCcE0771948274f84));
    }
    function test_base() external {
        address[] memory f = new address[](2);
        f[0] = 0x847bBE8b474e0820215f818858e23F5f5591855A;
        f[1] = 0x7beD01f8482fF686F025628e7780ca6C1f0559fc;
        _run("BASE_RPC_URL", p.callsBase(), f);
    }
}
