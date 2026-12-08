// SPDX-License-Identifier: MIT
pragma solidity ^0.8.25;

import {Script, console2} from "forge-std/Script.sol";

/// @title Proposal 20 — Dispenser manager update + unpause, Nevermined mech-factory retirement, and
///        legacy StakingToken implementation retirement
/// @dev Nine Governor actions, all value 0.
///      Ethereum (direct Timelock calls):
///        a) Tokenomics.changeManagers(0, 0, DISPENSER_PROXY) — set the Tokenomics dispenser manager to the
///           Dispenser proxy 0x78Bd94F4 (zero args leave treasury/depository unchanged).
///        b) Treasury.changeManagers(0, 0, DISPENSER_PROXY) — set the Treasury dispenser manager to the same
///           proxy (zero args leave tokenomics/depository unchanged); authorises the proxy for withdrawals.
///        c) DispenserProxy.setPauseState(Unpaused=0) — unpause the Dispenser proxy.
///      Gnosis, Polygon, Optimism, Base (bridged to each chain's governance mediator):
///        d) MechMarketplace.setMechFactoryStatuses([nvmFactories], [false]) — disable the Nevermined
///           subscription mech factories (native and/or USDC) on that chain's marketplace.
///      Gnosis, Base (bridged to each chain's governance mediator):
///        e) StakingVerifier.setImplementationsStatuses([legacyImpl], [false], true) — remove the legacy
///           StakingToken implementation from the verifier whitelist, keeping the implementations check
///           enabled (setCheck=true leaves implementationsCheck == true, so the whitelist stays enforced).
///      Bridge encoding mirrors proposal 17: Gnosis via AMB -> HomeMediator (processMessageFromForeign),
///      Polygon via FxRoot -> FxGovernorTunnel, Optimism/Base via OP-stack L1CrossDomainMessenger ->
///      OptimismMessenger. The mediators unpack a packed (target, uint96 value, uint32 len, data) buffer.
contract Proposal20 is Script {
    struct Call { address target; bytes data; }

    // ---- L1 dispenser targets ----
    address internal constant TOKENOMICS      = 0xc096362fa6f4A4B1a9ea68b1043416f3381ce300; // gitleaks:allow - public TokenomicsProxy address, not a secret
    address internal constant TREASURY        = 0xa0DA53447C0f6C4987964d8463da7e6628B30f82;
    address internal constant DISPENSER_PROXY = 0x78Bd94F48CAe623CC74828eCbFEBE3bDF428D83D;

    // ---- L1 bridge entrypoints (called by the Timelock) ----
    address internal constant AMB_FOREIGN    = 0x4C36d2919e407f0Cc2Ee3c993ccF8ac26d9CE64e; // Gnosis AMB
    address internal constant FX_ROOT        = 0xfe5e5D361b2ad62c541bAb87C45a0B9B018389a2; // Polygon FxRoot
    address internal constant OPTIMISM_L1CDM = 0x25ace71c97B33Cc4729CF772ae268934F7ab5fA1;
    address internal constant BASE_L1CDM     = 0x866E82a600A1414e583f7F13623F1aC5d58b0Afa;

    // ---- L2 governance mediators (owner() of the L2 marketplaces) ----
    address internal constant GNOSIS_MEDIATOR    = 0x15bd56669F57192a97dF41A2aa8f4403e9491776;
    address internal constant FX_TUNNEL          = 0x9338b5153AE39BB89f50468E608eD9d764B755fD; // Polygon
    address internal constant OPTIMISM_MESSENGER = 0x87c511c8aE3fAF0063b3F3CF9C6ab96c4AA5C60c;
    address internal constant BASE_MESSENGER     = 0xE49CB081e8d96920C38aA7AB90cb0294ab4Bc8EA;

    // ---- L2 MechMarketplace proxies ----
    address internal constant GNOSIS_MKT   = 0x735FAAb1c4Ec41128c367AFb5c3baC73509f70bB;
    address internal constant POLYGON_MKT  = 0x343F2B005cF6D70bA610CD9F1F1927049414B582;
    address internal constant OPTIMISM_MKT = 0x46C0D07F55d4F9B5Eed2Fc9680B5953e5fd7b461;
    address internal constant BASE_MKT     = 0xf24eE42edA0fc9b33B7D41B06Ee8ccD2Ef7C5020;

    // ---- Nevermined subscription mech factories to disable (setMechFactoryStatuses -> false) ----
    address internal constant GNOSIS_NVM_NATIVE   = 0x65fd74C29463afe08c879a3020323DD7DF02DA57;
    address internal constant BASE_NVM_NATIVE     = 0x847bBE8b474e0820215f818858e23F5f5591855A;
    address internal constant BASE_NVM_USDC       = 0x7beD01f8482fF686F025628e7780ca6C1f0559fc;
    address internal constant POLYGON_NVM_USDC    = 0x43fB32f25dce34EB76c78C7A42C8F40F84BCD237;
    address internal constant OPTIMISM_NVM_USDC   = 0x02C26437B292D86c5F4F21bbCcE0771948274f84;

    // ---- Staking verifiers and legacy StakingToken implementations to retire (whitelist -> false) ----
    address internal constant GNOSIS_VERIFIER     = 0x1D59DadE4FAeA7771eC7221420012d413175404C;
    address internal constant BASE_VERIFIER       = 0x10c5525F77F13b28f42c5626240c001c2D57CAd4;
    address internal constant GNOSIS_LEGACY_IMPL  = 0x9fFC6B45568Dfb1A6a0d9577c6985B4B7cD46701;
    address internal constant BASE_LEGACY_IMPL    = 0x64003846B67D66AfdFb03325fa4292b76FCF182F;

    // ---- gas params (match proposal 17) ----
    uint32  internal constant OP_MIN_GAS = 2_000_000;
    uint256 internal constant AMB_GAS    = 2_000_000;

    string internal constant DESCRIPTION =
        "Olas protocol maintenance. On Ethereum, three direct Timelock calls complete the staking-incentive Dispenser cutover: the dispenser manager of the Tokenomics contract at 0xc096362fa6f4A4B1a9ea68b1043416f3381ce300 is set to the Dispenser proxy at 0x78Bd94F48CAe623CC74828eCbFEBE3bDF428D83D, the dispenser manager of the Treasury contract at 0xa0DA53447C0f6C4987964d8463da7e6628B30f82 is set to the same Dispenser proxy, and that Dispenser proxy has its pause state set to unpaused. On four chains, the Nevermined subscription mech factories are retired by setting their marketplace allowlist status to false: on Gnosis the native subscription factory at 0x65fd74C29463afe08c879a3020323DD7DF02DA57 on the marketplace at 0x735FAAb1c4Ec41128c367AFb5c3baC73509f70bB; on Base the native and USDC subscription factories at 0x847bBE8b474e0820215f818858e23F5f5591855A and 0x7beD01f8482fF686F025628e7780ca6C1f0559fc on the marketplace at 0xf24eE42edA0fc9b33B7D41B06Ee8ccD2Ef7C5020; on Polygon the USDC subscription factory at 0x43fB32f25dce34EB76c78C7A42C8F40F84BCD237 on the marketplace at 0x343F2B005cF6D70bA610CD9F1F1927049414B582; and on Optimism the USDC subscription factory at 0x02C26437B292D86c5F4F21bbCcE0771948274f84 on the marketplace at 0x46C0D07F55d4F9B5Eed2Fc9680B5953e5fd7b461. On two chains, the legacy StakingToken implementation is retired from the staking verifier whitelist by setting its status to false while keeping the implementations whitelist check enabled: on Gnosis the implementation at 0x9fFC6B45568Dfb1A6a0d9577c6985B4B7cD46701 on the staking verifier at 0x1D59DadE4FAeA7771eC7221420012d413175404C, and on Base the implementation at 0x64003846B67D66AfdFb03325fa4292b76FCF182F on the staking verifier at 0x10c5525F77F13b28f42c5626240c001c2D57CAd4. The Ethereum calls are direct Timelock calls; the Gnosis, Polygon, Optimism and Base calls are bridged to their governance mediators. Each action carries no value. In accordance with Autonolas DAO Constitution at ipfs://bafybeibrhz6hnxsxcbv7dkzerq4chssotexb276pidzwclbytzj7m4t47u";

    // ================= inner-call encoders =================
    function cDisable(address[] memory factories) internal pure returns (bytes memory) {
        bool[] memory ss = new bool[](factories.length); // all false
        return abi.encodeWithSignature("setMechFactoryStatuses(address[],bool[])", factories, ss);
    }
    // Retire a single legacy StakingToken implementation; setCheck=true keeps implementationsCheck enforced
    // (a false here would disable the whitelist entirely — not intended).
    function cDisableImpl(address impl) internal pure returns (bytes memory) {
        address[] memory impls = new address[](1); impls[0] = impl;
        bool[] memory ss = new bool[](1); // single false
        return abi.encodeWithSignature("setImplementationsStatuses(address[],bool[],bool)", impls, ss, true);
    }

    // ================= bridge wrappers (mirror proposal 17) =================
    function pk(Call memory c) internal pure returns (bytes memory) {
        return abi.encodePacked(c.target, uint96(0), uint32(c.data.length), c.data);
    }
    function packAll(Call[] memory cs) public pure returns (bytes memory out) {
        for (uint256 i; i < cs.length; ++i) out = bytes.concat(out, pk(cs[i]));
    }
    function gnosisMsg(Call[] memory cs) internal pure returns (bytes memory) {
        bytes memory inner = abi.encodeWithSignature("processMessageFromForeign(bytes)", packAll(cs));
        return abi.encodeWithSignature("requireToPassMessage(address,bytes,uint256)", GNOSIS_MEDIATOR, inner, AMB_GAS);
    }
    function polygonMsg(Call[] memory cs) internal pure returns (bytes memory) {
        return abi.encodeWithSignature("sendMessageToChild(address,bytes)", FX_TUNNEL, packAll(cs));
    }
    function opMsg(address messenger, Call[] memory cs) internal pure returns (bytes memory) {
        bytes memory inner = abi.encodeWithSignature("processMessageFromSource(bytes)", packAll(cs));
        return abi.encodeWithSignature("sendMessage(address,bytes,uint32)", messenger, inner, OP_MIN_GAS);
    }

    // ================= per-chain NVM-disable call lists (for destination-leg tests) =================
    function callsGnosis() public pure returns (Call[] memory cs) {
        address[] memory f = new address[](1); f[0] = GNOSIS_NVM_NATIVE;
        cs = new Call[](1); cs[0] = Call(GNOSIS_MKT, cDisable(f));
    }
    function callsPolygon() public pure returns (Call[] memory cs) {
        address[] memory f = new address[](1); f[0] = POLYGON_NVM_USDC;
        cs = new Call[](1); cs[0] = Call(POLYGON_MKT, cDisable(f));
    }
    function callsOptimism() public pure returns (Call[] memory cs) {
        address[] memory f = new address[](1); f[0] = OPTIMISM_NVM_USDC;
        cs = new Call[](1); cs[0] = Call(OPTIMISM_MKT, cDisable(f));
    }
    function callsBase() public pure returns (Call[] memory cs) {
        address[] memory f = new address[](2); f[0] = BASE_NVM_NATIVE; f[1] = BASE_NVM_USDC;
        cs = new Call[](1); cs[0] = Call(BASE_MKT, cDisable(f));
    }

    // ================= per-chain verifier-disable call lists (for destination-leg tests) =================
    function callsGnosisVerifier() public pure returns (Call[] memory cs) {
        cs = new Call[](1); cs[0] = Call(GNOSIS_VERIFIER, cDisableImpl(GNOSIS_LEGACY_IMPL));
    }
    function callsBaseVerifier() public pure returns (Call[] memory cs) {
        cs = new Call[](1); cs[0] = Call(BASE_VERIFIER, cDisableImpl(BASE_LEGACY_IMPL));
    }

    // ================= assembly =================
    function buildProposal()
        public
        pure
        returns (address[] memory targets, uint256[] memory values, bytes[] memory calldatas, string memory description)
    {
        targets = new address[](9);
        values = new uint256[](9); // all zero
        calldatas = new bytes[](9);

        // [0] Tokenomics: set dispenser manager (treasury + depository args zero -> unchanged)
        targets[0] = TOKENOMICS;
        calldatas[0] = abi.encodeWithSignature("changeManagers(address,address,address)", address(0), address(0), DISPENSER_PROXY);

        // [1] Treasury: set dispenser manager (tokenomics + depository args zero -> unchanged)
        targets[1] = TREASURY;
        calldatas[1] = abi.encodeWithSignature("changeManagers(address,address,address)", address(0), address(0), DISPENSER_PROXY);

        // [2] Dispenser proxy: unpause (Unpaused = 0)
        targets[2] = DISPENSER_PROXY;
        calldatas[2] = abi.encodeWithSignature("setPauseState(uint8)", uint8(0));

        // [3] Gnosis NVM retirement (bridged via AMB -> HomeMediator)
        targets[3] = AMB_FOREIGN;
        calldatas[3] = gnosisMsg(callsGnosis());

        // [4] Polygon NVM retirement (bridged via FxRoot -> FxGovernorTunnel)
        targets[4] = FX_ROOT;
        calldatas[4] = polygonMsg(callsPolygon());

        // [5] Optimism NVM retirement (bridged via OP-stack L1CDM -> OptimismMessenger)
        targets[5] = OPTIMISM_L1CDM;
        calldatas[5] = opMsg(OPTIMISM_MESSENGER, callsOptimism());

        // [6] Base NVM retirement (bridged via OP-stack L1CDM -> OptimismMessenger)
        targets[6] = BASE_L1CDM;
        calldatas[6] = opMsg(BASE_MESSENGER, callsBase());

        // [7] Gnosis legacy StakingToken implementation retirement (bridged via AMB -> HomeMediator)
        targets[7] = AMB_FOREIGN;
        calldatas[7] = gnosisMsg(callsGnosisVerifier());

        // [8] Base legacy StakingToken implementation retirement (bridged via OP-stack L1CDM -> OptimismMessenger)
        targets[8] = BASE_L1CDM;
        calldatas[8] = opMsg(BASE_MESSENGER, callsBaseVerifier());

        description = DESCRIPTION;
    }

    function run() external pure {
        (address[] memory targets, uint256[] memory values, bytes[] memory calldatas, string memory description) =
            buildProposal();
        uint256 totalValue;
        for (uint256 i; i < targets.length; ++i) {
            console2.log("---- entry", i);
            console2.log("target", targets[i]);
            console2.log("value ", values[i]);
            console2.logBytes(calldatas[i]);
            totalValue += values[i];
        }
        console2.log("entries:", targets.length);
        console2.log("total ETH value (wei):", totalValue);
        bytes32 descHash = keccak256(bytes(description));
        console2.log("descriptionHash:");
        console2.logBytes32(descHash);
        bytes32 pid = keccak256(abi.encode(targets, values, calldatas, descHash));
        console2.log("proposalId (hex):");
        console2.logBytes32(pid);
        console2.log("proposalId (uint):", uint256(pid));
    }
}
