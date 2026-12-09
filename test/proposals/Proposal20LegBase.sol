// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test, console2} from "forge-std/Test.sol";
import {Proposal20} from "../../scripts/proposals/proposal_20/Proposal20.s.sol";

interface IMediator {
    function processMessageFromSource(bytes memory data) external; // OP-stack messengers
    function processMessageFromForeign(bytes memory data) external; // Gnosis HomeMediator
    function processMessageFromRoot(uint256, address, bytes memory) external; // Polygon FxGovernorTunnel
    function CDMContractProxyHome() external view returns (address); // OP-stack L2 relayer (L2CrossDomainMessenger)
    function AMBContractProxyHome() external view returns (address); // Gnosis AMB (home)
    function fxChild() external view returns (address); // Polygon FxChild
}

interface IOwned {
    function owner() external view returns (address);
}

/// @dev Shared destination-leg delivery for the bridged proposal-20 legs. Rather than pranking the
///      target's owner() and calling it directly (which would pass even with a wrong owner, then fail on
///      real delivery), each leg reproduces the ACTUAL bridge path: it decodes the proposal's own L1 entry
///      (buildProposal()[i] — byte-identical to calldata.json, as Proposal20Artifacts asserts) to recover
///      (mediator, delivered-bytes), then calls the mediator's bridge entrypoint AS that chain's relayer
///      with the cross-domain sender spoofed to the L1 Timelock. Consequences:
///        - owner()==mediator is asserted directly, and also enforced implicitly (a wrong owner makes the
///          onlyOwner inner call revert and the test fail);
///        - the gas the inner call actually consumes on L2 is measured against the bridged gas limit.
///      Mirrors the proposal-17 / proposal-19 destination-leg tests.
abstract contract Proposal20LegBase is Test {
    Proposal20 internal p;

    // L1 Timelock — the source/foreign governor the mediators authorise.
    address internal constant TIMELOCK = 0x3C1fF68f5aa342D296d4DEe4Bb1cACCA912D95fE;
    // Gas limit the L1 entries forward to L2 (AMB_GAS / OP_MIN_GAS in Proposal20); L2 execution must fit.
    uint256 internal constant BRIDGED_GAS_LIMIT = 2_000_000;

    // L1 bridge entrypoints each entry must dispatch through (per chain; must match Proposal20.s.sol).
    address internal constant AMB_FOREIGN = 0x4C36d2919e407f0Cc2Ee3c993ccF8ac26d9CE64e; // Gnosis
    address internal constant FX_ROOT = 0xfe5e5D361b2ad62c541bAb87C45a0B9B018389a2; // Polygon
    address internal constant OPTIMISM_L1CDM = 0x25ace71c97B33Cc4729CF772ae268934F7ab5fA1;
    address internal constant BASE_L1CDM = 0x866E82a600A1414e583f7F13623F1aC5d58b0Afa;

    function setUp() public virtual {
        p = new Proposal20();
        vm.makePersistent(address(p));
    }

    function _strip(bytes memory d) internal pure returns (bytes memory out) {
        out = new bytes(d.length - 4);
        for (uint256 i; i < out.length; ++i) {
            out[i] = d[i + 4];
        }
    }

    /// @dev Decode entry `i` into the mediator it bridges to and the exact bytes that mediator receives
    ///      (already carrying the processMessageFrom* selector).
    function _leg(uint256 i) internal view returns (address l1, address mediator, bytes memory delivered) {
        (address[] memory targets,, bytes[] memory calldatas,) = p.buildProposal();
        l1 = targets[i];
        bytes memory args = _strip(calldatas[i]);
        bytes4 sel = bytes4(calldatas[i]);
        if (sel == bytes4(keccak256("requireToPassMessage(address,bytes,uint256)"))) {
            // Gnosis AMB: inner is processMessageFromForeign(packed)
            (mediator, delivered,) = abi.decode(args, (address, bytes, uint256));
        } else if (sel == bytes4(keccak256("sendMessage(address,bytes,uint32)"))) {
            // OP-stack L1CDM: inner is processMessageFromSource(packed)
            (mediator, delivered,) = abi.decode(args, (address, bytes, uint32));
        } else if (sel == bytes4(keccak256("sendMessageToChild(address,bytes)"))) {
            // Polygon FxRoot: wrap the packed buffer the FxGovernorTunnel receives from the FxChild
            bytes memory packed;
            (mediator, packed) = abi.decode(args, (address, bytes));
            delivered =
                abi.encodeWithSignature("processMessageFromRoot(uint256,address,bytes)", uint256(1), TIMELOCK, packed);
        } else {
            revert("unexpected L1 selector");
        }
    }

    /// @dev Deliver entry `entry` to its mediator as the real relayer (cross-domain sender spoofed to the
    ///      Timelock); assert the entry bridges via `expectedL1`, that every `ownedTargets` is owned by the
    ///      mediator, and that the L2 gas consumed fits the bridged limit. Returns the mediator and the gas.
    function _deliver(uint256 entry, address expectedL1, address[] memory ownedTargets)
        internal
        returns (address mediator, uint256 gasUsed)
    {
        address l1;
        bytes memory delivered;
        (l1, mediator, delivered) = _leg(entry);

        // The entry must dispatch via the expected L1 bridge entrypoint for THIS chain (so a wrong-chain
        // messenger can't pass against the forked chain's mediator).
        assertEq(l1, expectedL1, "entry bridges via the wrong L1 entrypoint");

        // The governance mediator must own every target the inner calls hit, or the onlyOwner call reverts.
        for (uint256 k; k < ownedTargets.length; ++k) {
            assertEq(IOwned(ownedTargets[k]).owner(), mediator, "target owner() != bridging mediator");
        }

        bytes4 sel = bytes4(delivered);
        address relayer;
        if (sel == IMediator.processMessageFromForeign.selector) {
            relayer = IMediator(mediator).AMBContractProxyHome();
            vm.mockCall(relayer, abi.encodeWithSignature("messageSender()"), abi.encode(TIMELOCK));
        } else if (sel == IMediator.processMessageFromSource.selector) {
            relayer = IMediator(mediator).CDMContractProxyHome();
            vm.mockCall(relayer, abi.encodeWithSignature("xDomainMessageSender()"), abi.encode(TIMELOCK));
        } else if (sel == IMediator.processMessageFromRoot.selector) {
            relayer = IMediator(mediator).fxChild(); // sender carried in-args; no mock needed
        } else {
            revert("unexpected mediator selector");
        }

        vm.prank(relayer);
        uint256 g0 = gasleft();
        (bool ok, bytes memory ret) = mediator.call(delivered);
        gasUsed = g0 - gasleft();
        if (!ok) {
            assembly {
                revert(add(ret, 32), mload(ret))
            }
        }

        assertLt(gasUsed, BRIDGED_GAS_LIMIT, "L2 execution exceeds bridged gas limit");
        console2.log("fork block:", block.number);
        console2.log("mediator  :", mediator);
        console2.log("L2 gas used:", gasUsed);
    }
}
