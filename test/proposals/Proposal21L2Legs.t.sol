// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test, console2} from "forge-std/Test.sol";
import {Proposal21} from "../../scripts/proposals/proposal_21/Proposal21.s.sol";

interface IMediator {
    function processMessageFromSource(bytes memory data) external; // OP-stack messengers
    function processMessageFromForeign(bytes memory data) external; // Gnosis HomeMediator
    function processMessageFromRoot(uint256, address, bytes memory) external; // Polygon FxGovernorTunnel
    function CDMContractProxyHome() external view returns (address);
    function AMBContractProxyHome() external view returns (address);
    function fxChild() external view returns (address);
}

interface IStakingFactory {
    function owner() external view returns (address);
    function verifier() external view returns (address);
    function mapInstanceParams(address) external view returns (address, address, bool);
    function verifyInstance(address) external view returns (bool);
}

interface IStakingVerifier {
    function owner() external view returns (address);
    function minStakingDepositLimit() external view returns (uint256);
    function timeForEmissionsLimit() external view returns (uint256);
    function numServicesLimit() external view returns (uint256);
    function apyLimit() external view returns (uint256);
}

/// @dev Destination legs for proposal 21. Each test forks the destination chain, decodes the proposal's own
///      L1 entry (byte-identical to calldata.json, as Proposal21Artifacts asserts), delivers it through the
///      mediator's bridge entrypoint as the chain's relayer with the sender spoofed to the L1 Timelock (or, on
///      Arbitrum/Robinhood, calls the ticket target as the aliased Timelock) within the bridged gas limit, and
///      asserts the end state: limits set, every listed contract disabled, and every contract of the current
///      staking set still enabled and passing the verifier.
///      Forks at latest by default; set <CHAIN>_FORK_BLOCK (with an archive RPC) to replay a recorded block.
/// Run: forge test --match-contract Proposal21L2Legs -vv
contract Proposal21L2Legs is Test {
    Proposal21 internal p;

    address internal constant TIMELOCK = 0x3C1fF68f5aa342D296d4DEe4Bb1cACCA912D95fE;
    address internal constant TL_ALIAS = 0x4d30F68F5AA342d296d4deE4bB1Cacca912dA70F;
    uint256 internal constant BRIDGED_GAS_LIMIT = 2_000_000;

    function setUp() public {
        p = new Proposal21();
        vm.makePersistent(address(p));
    }

    // The current staking set, which must stay enabled.
    function _kept(uint256 chainId) internal pure returns (address[] memory a) {
        if (chainId == 100) {
            a = new address[](5);
            a[0] = 0x9C254A169D71cFF6766D9702425Ec467B62B95EC; // Omenstrat VIII
            a[1] = 0x36CB5b4e6befc5Cc3f6801Cc290C3d9148f6D7Cf; // Omenstrat IX
            a[2] = 0xd467492f65FCA11786982b9743ed4E1F79cE81A1; // Omenstrat X
            a[3] = 0xe09B0b884A0d483f52BE854CdaaA59e0150bF9c2; // Connect I
            a[4] = 0xC6860D6127fa605403f1567513D9c6ebfB8A278A; // Connect II
        }
        if (chainId == 137) {
            a = new address[](3);
            a[0] = 0x003685C1F4B978e4D975D2457f707e8d6Eedc62E; // Polystrat VIII
            a[1] = 0x1eFb70d9e7ec63F7CC51BF684E3e4AF54eF3CE46; // Polystrat VII
            a[2] = 0x1674997dA73Bfb3116aC251fF9E1dB2905D18223; // Polystrat IX
        }
        if (chainId == 10) {
            a = new address[](3);
            a[0] = 0x767F4101183Ca56325270facbF0FcdDFEfd043aA; // Optimus V
            a[1] = 0x307a23a821f7B837308cfd7673650674B5780b36; // Optimus VI
            a[2] = 0xaDa8AFB446576483B791f58Da33b20ebd217c1fE; // Optimus IV
        }
        if (chainId == 8453) {
            a = new address[](3);
            a[0] = 0x180E4A9A59BA5B6817fA0668A864343147E8A63b; // Basius IV
            a[1] = 0xad7f7DE6909f1DE49c14F4003d37485A02012159; // Basius V
            a[2] = 0x3639E1C2F9a7FF11aAdD239Cd778A7b5af39820b; // Basius VI
        }
        if (chainId == 4663) {
            a = new address[](3);
            a[0] = 0x228DC61b838D6eD82347a93aA2cd3e28544808Ea; // Connect I
            a[1] = 0x009Cda4D71c56Db6A1bac850483DB8E01D32884E; // Connect II
            a[2] = 0x7Bb72fa48b274672Cb6A362045cdCf470aEe99b2; // Connect III
        }
    }

    function _fork(string memory name, string memory defaultRpc) internal {
        string memory rpc = vm.envOr(string.concat(name, "_RPC_URL"), defaultRpc);
        uint256 blk = vm.envOr(string.concat(name, "_FORK_BLOCK"), uint256(0));
        if (blk == 0) vm.createSelectFork(rpc);
        else vm.createSelectFork(rpc, blk);
    }

    function _strip(bytes memory d) internal pure returns (bytes memory out) {
        out = new bytes(d.length - 4);
        for (uint256 i; i < out.length; ++i) out[i] = d[i + 4];
    }

    function _enabled(uint256 chainId, address a) internal view returns (bool e) {
        (,, e) = IStakingFactory(p.stakingFactory(chainId)).mapInstanceParams(a);
    }

    function _pre(uint256 chainId, address owner) internal view {
        IStakingFactory f = IStakingFactory(p.stakingFactory(chainId));
        assertEq(f.owner(), owner, "factory owner != bridged sender");
        assertEq(f.verifier(), p.stakingVerifier(chainId), "unexpected verifier");
        assertEq(IStakingVerifier(p.stakingVerifier(chainId)).owner(), owner, "verifier owner != bridged sender");
        address[] memory a = p.instances(chainId);
        for (uint256 i; i < a.length; ++i) assertTrue(_enabled(chainId, a[i]), "listed contract not enabled pre-exec");
    }

    function _post(uint256 chainId, uint256 gasUsed) internal view {
        IStakingVerifier v = IStakingVerifier(p.stakingVerifier(chainId));
        assertEq(v.minStakingDepositLimit(), 5000 ether);
        assertEq(v.timeForEmissionsLimit(), 2592000);
        assertEq(v.numServicesLimit(), 44);
        assertEq(v.apyLimit(), 0.101 ether);
        address[] memory a = p.instances(chainId);
        for (uint256 i; i < a.length; ++i) assertFalse(_enabled(chainId, a[i]), "listed contract still enabled");
        address[] memory k = _kept(chainId);
        for (uint256 i; i < k.length; ++i) {
            assertTrue(_enabled(chainId, k[i]), "current contract disabled");
            assertTrue(IStakingFactory(p.stakingFactory(chainId)).verifyInstance(k[i]), "current contract fails verifier");
        }
        console2.log("chain, fork block:", chainId, block.number);
        console2.log("removed, kept    :", a.length, k.length);
        console2.log("L2 gas           :", gasUsed);
    }

    function _mediatorLeg(uint256 chainId, uint256 entry, address l1) internal {
        (address[] memory t,, bytes[] memory c,) = p.buildProposal();
        assertEq(t[entry], l1, "wrong L1 bridge entrypoint");
        address mediator;
        bytes memory delivered;
        address relayer;
        if (chainId == 100) {
            uint256 g;
            (mediator, delivered, g) = abi.decode(_strip(c[entry]), (address, bytes, uint256));
            assertEq(g, BRIDGED_GAS_LIMIT);
            relayer = IMediator(mediator).AMBContractProxyHome();
            vm.mockCall(relayer, abi.encodeWithSignature("messageSender()"), abi.encode(TIMELOCK));
        } else if (chainId == 137) {
            bytes memory packed;
            (mediator, packed) = abi.decode(_strip(c[entry]), (address, bytes));
            delivered = abi.encodeCall(IMediator.processMessageFromRoot, (1, TIMELOCK, packed));
            relayer = IMediator(mediator).fxChild();
        } else {
            uint32 g;
            (mediator, delivered, g) = abi.decode(_strip(c[entry]), (address, bytes, uint32));
            assertEq(g, BRIDGED_GAS_LIMIT);
            relayer = IMediator(mediator).CDMContractProxyHome();
            vm.mockCall(relayer, abi.encodeWithSignature("xDomainMessageSender()"), abi.encode(TIMELOCK));
        }
        _pre(chainId, mediator);
        vm.prank(relayer);
        uint256 g0 = gasleft();
        (bool ok,) = mediator.call{gas: BRIDGED_GAS_LIMIT}(delivered);
        g0 -= gasleft();
        assertTrue(ok, "delivery reverted within the bridged gas limit");
        _post(chainId, g0);
    }

    function _ticketLeg(uint256 chainId, uint256 first, uint256 count, address inbox) internal {
        (address[] memory t,, bytes[] memory c,) = p.buildProposal();
        _pre(chainId, TL_ALIAS);
        uint256 maxGas;
        for (uint256 i = first; i < first + count; ++i) {
            assertEq(t[i], inbox, "wrong inbox");
            (address to,,, address r1, address r2, uint256 gasLimit,, bytes memory data) =
                abi.decode(_strip(c[i]), (address, uint256, uint256, address, address, uint256, uint256, bytes));
            assertEq(r1, TL_ALIAS);
            assertEq(r2, TL_ALIAS);
            vm.prank(TL_ALIAS);
            uint256 g0 = gasleft();
            // leaves room for the 21000 base cost and calldata within the ticket gas limit
            (bool ok,) = to.call{gas: gasLimit - 50_000}(data);
            g0 -= gasleft();
            assertTrue(ok, "ticket call reverted");
            if (g0 > maxGas) maxGas = g0;
        }
        _post(chainId, maxGas);
    }

    function test_gnosis() public {
        _fork("GNOSIS", "https://rpc.gnosischain.com");
        _mediatorLeg(100, 4, 0x4C36d2919e407f0Cc2Ee3c993ccF8ac26d9CE64e);
    }
    function test_polygon() public {
        _fork("POLYGON", "https://polygon-bor-rpc.publicnode.com");
        _mediatorLeg(137, 5, 0xfe5e5D361b2ad62c541bAb87C45a0B9B018389a2);
    }
    function test_optimism() public {
        _fork("OPTIMISM", "https://optimism-rpc.publicnode.com");
        _mediatorLeg(10, 6, 0x25ace71c97B33Cc4729CF772ae268934F7ab5fA1);
    }
    function test_base() public {
        _fork("BASE", "https://base-rpc.publicnode.com");
        _mediatorLeg(8453, 7, 0x866E82a600A1414e583f7F13623F1aC5d58b0Afa);
    }
    function test_celo() public {
        _fork("CELO", "https://celo-rpc.publicnode.com");
        _mediatorLeg(42220, 8, 0x1AC1181fc4e4F877963680587AEAa2C90D7EbB95);
    }
    function test_mode() public {
        _fork("MODE", "https://mainnet.mode.network");
        _mediatorLeg(34443, 9, 0x95bDCA6c8EdEB69C98Bd5bd17660BaCef1298A6f);
    }
    function test_arbitrum() public {
        _fork("ARBITRUM", "https://arb1.arbitrum.io/rpc");
        _ticketLeg(42161, 10, 2, 0x4Dbd4fc535Ac27206064B68FfCf827b0A60BAB3f);
    }
    function test_robinhood() public {
        _fork("ROBINHOOD", "https://rpc.mainnet.chain.robinhood.com");
        _ticketLeg(4663, 12, 1, 0x1A07cc4BD17E0118BdB54D70990D2158AbAD7a2D);
    }
}
