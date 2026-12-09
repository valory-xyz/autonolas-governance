// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {console2} from "forge-std/Test.sol";
import {Proposal20LegBase} from "./Proposal20LegBase.sol";

interface IMkt {
    function mapMechFactories(address) external view returns (bool);
}

/// @dev Destination-leg proof for the four bridged Nevermined mech-factory retirements (entries 3–6:
///      Gnosis, Polygon, Optimism, Base). Each test forks the chain and reproduces the REAL bridge
///      delivery through the governance mediator (see Proposal20LegBase — so the L1 entrypoint,
///      owner()==mediator and the bridged gas limit are all asserted), then checks every targeted factory
///      flips enabled (true) -> disabled (false).
///
///      Forks are PINNED to the pre-execution blocks the recorded PASS was taken at (TEST_RECORD.md), so the
///      pre-state assertions stay valid after the proposal executes; override the RPC per chain. An archive
///      RPC is required for the pinned historical blocks. Run:
///        GNOSIS_RPC_URL=.. POLYGON_RPC_URL=.. OPTIMISM_RPC_URL=.. BASE_RPC_URL=.. \
///          forge test --match-contract Proposal20NvmLegs -vv
contract Proposal20NvmLegs is Proposal20LegBase {
    function _one(address a) internal pure returns (address[] memory f) {
        f = new address[](1);
        f[0] = a;
    }

    function _nvmLeg(uint256 entry, address expectedL1, address mkt, address[] memory factories) internal {
        // pre: every targeted factory is enabled
        for (uint256 i; i < factories.length; ++i) {
            assertTrue(IMkt(mkt).mapMechFactories(factories[i]), "factory not enabled pre-exec");
        }

        address[] memory owned = new address[](1);
        owned[0] = mkt;
        _deliver(entry, expectedL1, owned);

        // post: every targeted factory is disabled
        for (uint256 i; i < factories.length; ++i) {
            assertFalse(IMkt(mkt).mapMechFactories(factories[i]), "factory not disabled post-exec");
        }
        console2.log("OK NVM leg, marketplace:", mkt);
    }

    function test_gnosis() external {
        vm.createSelectFork(vm.envOr("GNOSIS_RPC_URL", string("https://rpc.gnosischain.com")), uint256(49696144));
        _nvmLeg(
            3, AMB_FOREIGN, 0x735FAAb1c4Ec41128c367AFb5c3baC73509f70bB, _one(0x65fd74C29463afe08c879a3020323DD7DF02DA57)
        );
    }

    function test_polygon() external {
        vm.createSelectFork(
            vm.envOr("POLYGON_RPC_URL", string("https://polygon-bor-rpc.publicnode.com")), uint256(98730509)
        );
        _nvmLeg(
            4, FX_ROOT, 0x343F2B005cF6D70bA610CD9F1F1927049414B582, _one(0x43fB32f25dce34EB76c78C7A42C8F40F84BCD237)
        );
    }

    function test_optimism() external {
        vm.createSelectFork(vm.envOr("OPTIMISM_RPC_URL", string("https://optimism.drpc.org")), uint256(160601246));
        _nvmLeg(
            5,
            OPTIMISM_L1CDM,
            0x46C0D07F55d4F9B5Eed2Fc9680B5953e5fd7b461,
            _one(0x02C26437B292D86c5F4F21bbCcE0771948274f84)
        );
    }

    function test_base() external {
        vm.createSelectFork(vm.envOr("BASE_RPC_URL", string("https://mainnet.base.org")), uint256(68054469));
        address[] memory f = new address[](2);
        f[0] = 0x847bBE8b474e0820215f818858e23F5f5591855A;
        f[1] = 0x7beD01f8482fF686F025628e7780ca6C1f0559fc;
        _nvmLeg(6, BASE_L1CDM, 0xf24eE42edA0fc9b33B7D41B06Ee8ccD2Ef7C5020, f);
    }
}
