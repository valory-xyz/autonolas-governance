// SPDX-License-Identifier: MIT
pragma solidity ^0.8.25;

import {Script, console2} from "forge-std/Script.sol";

/// @title Proposal 21 - Olas staking parameters, verifier limits and staking factory maintenance
/// @dev Thirteen Governor actions.
///      Ethereum (direct Timelock calls):
///        [0] VoteWeighting.removeNominee(nominee, 8453)
///        [1] Tokenomics.changeStakingParams(2000 OLAS, 50) - effective from the epoch after execution
///        [2] StakingVerifier.changeStakingLimits(...)   [3] StakingFactory.removeInstance(...)
///      Gnosis [4], Polygon [5], Optimism [6], Base [7], Celo [8], Mode [9]: one bridged message each to the
///      chain's governance mediator, carrying changeStakingLimits followed by one removeInstance per contract.
///      Arbitrum [10-11], Robinhood [12]: the targets are owned by the L2 alias of the Timelock (no mediator),
///      so each call is its own retryable ticket. These are the only entries carrying value.
///      Bridge encoding mirrors proposals 17 and 20.
contract Proposal21 is Script {
    struct Call { address target; bytes data; }

    // ---- L1 targets ----
    address internal constant VOTE_WEIGHTING = 0xe8748e2CE2a4621425499bd26Aa8EF95Cf0C0730;
    address internal constant TOKENOMICS     = 0xc096362fa6f4A4B1a9ea68b1043416f3381ce300; // gitleaks:allow - public TokenomicsProxy address, not a secret

    // ---- L1 bridge entrypoints (called by the Timelock) ----
    address internal constant AMB_FOREIGN     = 0x4C36d2919e407f0Cc2Ee3c993ccF8ac26d9CE64e; // Gnosis AMB
    address internal constant FX_ROOT         = 0xfe5e5D361b2ad62c541bAb87C45a0B9B018389a2; // Polygon FxRoot
    address internal constant OPTIMISM_L1CDM  = 0x25ace71c97B33Cc4729CF772ae268934F7ab5fA1;
    address internal constant BASE_L1CDM      = 0x866E82a600A1414e583f7F13623F1aC5d58b0Afa;
    address internal constant CELO_L1CDM      = 0x1AC1181fc4e4F877963680587AEAa2C90D7EbB95;
    address internal constant MODE_L1CDM      = 0x95bDCA6c8EdEB69C98Bd5bd17660BaCef1298A6f;
    address internal constant ARBITRUM_INBOX  = 0x4Dbd4fc535Ac27206064B68FfCf827b0A60BAB3f;
    address internal constant ROBINHOOD_INBOX = 0x1A07cc4BD17E0118BdB54D70990D2158AbAD7a2D;

    // ---- L2 governance mediators (owner() of the L2 targets) ----
    address internal constant GNOSIS_MEDIATOR    = 0x15bd56669F57192a97dF41A2aa8f4403e9491776;
    address internal constant FX_TUNNEL          = 0x9338b5153AE39BB89f50468E608eD9d764B755fD; // Polygon
    address internal constant OPTIMISM_MESSENGER = 0x87c511c8aE3fAF0063b3F3CF9C6ab96c4AA5C60c;
    address internal constant BASE_MESSENGER     = 0xE49CB081e8d96920C38aA7AB90cb0294ab4Bc8EA;
    address internal constant CELO_MESSENGER     = 0xC14E191A64a7FB0e5790a8a0B9a58683dFFce04d;
    address internal constant MODE_MESSENGER     = 0x9338b5153AE39BB89f50468E608eD9d764B755fD;
    // Arbitrum/Robinhood: aliased Timelock, msg.sender on L2 and both refund addresses.
    address internal constant TL_ALIAS           = 0x4d30F68F5AA342d296d4deE4bB1Cacca912dA70F;

    // ---- gas params (match proposal 17) ----
    uint32  internal constant OP_MIN_GAS = 2_000_000;
    uint256 internal constant AMB_GAS    = 2_000_000;
    uint256 internal constant ARB_GAS_LIMIT       = 300_000;
    uint256 internal constant ARB_MAX_FEE_PER_GAS = 0.05 gwei;
    // Submission fee = (1400 + 6 * calldata length) * L1 base fee. Execute while base fee <= this ceiling.
    uint256 internal constant ARB_BASEFEE_CEILING = 50 gwei;

    // ---- parameters ----
    address internal constant NOMINEE          = 0x98B92A0ef4967CBcD7cA6fffFF0A605dC48720A8;
    uint256 internal constant NOMINEE_CHAIN_ID = 8453;
    uint256 internal constant MAX_STAKING_INCENTIVE = 2000 ether; // from 60000 ether
    uint256 internal constant MIN_STAKING_WEIGHT    = 50;         // unchanged
    uint256 internal constant LIM_MIN_DEP   = 5000 ether;  // from 10000 ether
    uint256 internal constant LIM_TIME_EMIS = 2592000;     // unchanged
    uint256 internal constant LIM_NUM_SVC   = 44;          // unchanged
    uint256 internal constant LIM_APY       = 0.101 ether; // from 3 ether

    string internal constant DESCRIPTION =
        "Olas protocol maintenance of the Olas staking mechanism (AIP-4) across nine chains. On Ethereum, the nominee 0x98B92A0ef4967CBcD7cA6fffFF0A605dC48720A8 on chain Id 8453 is removed from the VoteWeighting contract at 0xe8748e2CE2a4621425499bd26Aa8EF95Cf0C0730, and the staking parameters of the Tokenomics contract at 0xc096362fa6f4A4B1a9ea68b1043416f3381ce300 are updated by setting the maximum staking incentive per nominee per epoch to 2000 OLAS (from 60000 OLAS), keeping the minimum staking weight unchanged at 50 basis points, with effect from the epoch following execution. On nine chains, the limits that the staking verifier applies to newly created staking contracts are updated: the staking deposit limit is set to 5000 OLAS (from 10000 OLAS) and the per-year reward limit parameter is set to 0.101e18 (from 3e18), while the emissions period limit of 2592000 seconds and the limit of 44 services per contract stay unchanged. The staking verifiers are 0x4503b79d468e81Ad2d4bd6Db991810da269bA777 on Ethereum, 0x1D59DadE4FAeA7771eC7221420012d413175404C on Gnosis, 0x8Bc0a5c5B1612A16983B01ecd7ae130E728390CB on Polygon, 0x526E064cB694E8f5B7DB299158e17F33055B3943 on Optimism, 0x10c5525F77F13b28f42c5626240c001c2D57CAd4 on Base, 0x4aba1Cf7a39a51D75cBa789f5f21cf4882162519 on Celo, 0x87c511c8aE3fAF0063b3F3CF9C6ab96c4AA5C60c on Mode, 0x7Fd1F4b764fA41d19fe3f63C85d12bf64d2bbf68 on Arbitrum, 0x75D529FAe220bC8db714F0202193726b46881B76 on Robinhood. On eight chains, 156 staking contracts outside the current staking set are removed from the staking factory: 1 on Ethereum (factory 0xEBdde456EA288b49f7D5975E7659bA1Ccf607efc), 66 on Gnosis (factory 0xb0228CA253A88Bc8eb4ca70BCAC8f87b381f4700), 15 on Polygon (factory 0x46C0D07F55d4F9B5Eed2Fc9680B5953e5fd7b461), 8 on Optimism (factory 0xa45E64d13A30a51b91ae0eb182e88a40e9b18eD8), 55 on Base (factory 0x1cEe30D08943EB58EFF84DD1AB44a6ee6FEff63a), 3 on Celo (factory 0x1c2cD884127b080F940b7546c1e9aaf525b1FA55), 7 on Mode (factory 0x75D529FAe220bC8db714F0202193726b46881B76), 1 on Arbitrum (factory 0xEB5638eefE289691EcE01943f768EDBF96258a80). They include contracts created by third parties. The full list is encoded in the proposal calldata. Removal is permanent and means that no further staking incentives are delivered to those contracts; OLAS they already hold is not moved, and staked services can still be unstaked. The 17 contracts of the current staking set, listed in the proposal documentation, stay enabled. The Ethereum calls are direct Timelock calls, the Gnosis, Polygon, Optimism, Base, Celo and Mode calls are bridged to their governance mediators, and the Arbitrum and Robinhood calls are sent as retryable tickets. The actions carry a total value of 0.000345 ETH, which funds those tickets. In accordance with Autonolas DAO Constitution at ipfs://bafybeibrhz6hnxsxcbv7dkzerq4chssotexb276pidzwclbytzj7m4t47u";

    // ================= per-chain targets =================
    function stakingVerifier(uint256 chainId) public pure returns (address) {
        if (chainId == 1) return 0x4503b79d468e81Ad2d4bd6Db991810da269bA777; // Ethereum
        if (chainId == 100) return 0x1D59DadE4FAeA7771eC7221420012d413175404C; // Gnosis
        if (chainId == 137) return 0x8Bc0a5c5B1612A16983B01ecd7ae130E728390CB; // Polygon
        if (chainId == 10) return 0x526E064cB694E8f5B7DB299158e17F33055B3943; // Optimism
        if (chainId == 8453) return 0x10c5525F77F13b28f42c5626240c001c2D57CAd4; // Base
        if (chainId == 42220) return 0x4aba1Cf7a39a51D75cBa789f5f21cf4882162519; // Celo
        if (chainId == 34443) return 0x87c511c8aE3fAF0063b3F3CF9C6ab96c4AA5C60c; // Mode
        if (chainId == 42161) return 0x7Fd1F4b764fA41d19fe3f63C85d12bf64d2bbf68; // Arbitrum
        if (chainId == 4663) return 0x75D529FAe220bC8db714F0202193726b46881B76; // Robinhood
        revert("unknown chain");
    }

    function stakingFactory(uint256 chainId) public pure returns (address) {
        if (chainId == 1) return 0xEBdde456EA288b49f7D5975E7659bA1Ccf607efc; // Ethereum
        if (chainId == 100) return 0xb0228CA253A88Bc8eb4ca70BCAC8f87b381f4700; // Gnosis
        if (chainId == 137) return 0x46C0D07F55d4F9B5Eed2Fc9680B5953e5fd7b461; // Polygon
        if (chainId == 10) return 0xa45E64d13A30a51b91ae0eb182e88a40e9b18eD8; // Optimism
        if (chainId == 8453) return 0x1cEe30D08943EB58EFF84DD1AB44a6ee6FEff63a; // Base
        if (chainId == 42220) return 0x1c2cD884127b080F940b7546c1e9aaf525b1FA55; // Celo
        if (chainId == 34443) return 0x75D529FAe220bC8db714F0202193726b46881B76; // Mode
        if (chainId == 42161) return 0xEB5638eefE289691EcE01943f768EDBF96258a80; // Arbitrum
        if (chainId == 4663) return 0x1BD1505B711Fb58C54ca3712e6BEf47A133892d9; // Robinhood
        revert("unknown chain");
    }

    // ================= staking contracts to remove, with their metadata names =================
    function _ethereumInstances() internal pure returns (address[] memory a) {
        a = new address[](1);
        a[0] = 0x5A40e2661b3eE672e945445f885f975a51a6C461; // MarketPlace Supply Alpha
    }

    function _gnosisInstances() internal pure returns (address[] memory a) {
        a = new address[](66);
        a[0] = 0xeF44Fb0842DDeF59D37f85D61A1eF492bbA6135d; // Pearl Beta
        a[1] = 0x389B46c259631Acd6a69Bde8B6cEe218230bAE8C; // Quickstart Beta - Hobbyist
        a[2] = 0x5344B7DD311e5d3DdDd46A4f71481bD7b05AAA3e; // Quickstart Beta - Expert
        a[3] = 0xb964e44c126410df341ae04B13aB10A985fE3513; // Quickstart Beta - Expert 2
        a[4] = 0x80faD33Cadb5F53f9D29F02Db97D682E8b101618; // Quickstart Beta - Expert 3
        a[5] = 0x1c2F82413666d2a3fD8bC337b0268e62dDF67434; // Pearl Beta 2
        a[6] = 0x238EB6993b90a978ec6AAD7530d6429c949C08DA; // Quickstart Beta - Hobbyist 2
        a[7] = 0xDaF34eC46298b53a3d24CBCb431E84eBd23927dA; // Pearl Beta - Mech Marketplace
        a[8] = 0x998dEFafD094817EF329f6dc79c703f1CF18bC90; // Mech Service - Mech Marketplace
        a[9] = 0xaD9d891134443B443D7F30013c7e14Fe27F2E029; // Quickstart Beta - Expert 4
        a[10] = 0xE56dF1E563De1B10715cB313D514af350D207212; // Quickstart Beta - Expert 5
        a[11] = 0xBd59Ff0522aA773cB6074ce83cD1e4a05A457bc1; // Pearl Beta 3
        a[12] = 0x3052451e1eAee78e62E169AfdF6288F8791F2918; // Pearl Beta 4
        a[13] = 0x4Abe376Fda28c2F43b84884E5f822eA775DeA9F4; // Pearl Beta 5
        a[14] = 0x2546214aEE7eEa4bEE7689C81231017CA231Dc93; // Quickstart Beta - Expert 6
        a[15] = 0xD7A3C8b975f71030135f1a66e9e23164d54fF455; // Quickstart Beta - Expert 7
        a[16] = 0x356C108D49C5eebd21c84c04E9162de41933030c; // Quickstart Beta - Expert 8
        a[17] = 0x17dBAe44BC5618Cc254055b386A29576b4F87015; // Quickstart Beta - Expert 9
        a[18] = 0xB0ef657b8302bd2c74B6E6D9B2b4b39145b19c6f; // Quickstart Beta - Expert 10
        a[19] = 0x3112c1613eAC3dBAE3D4E38CeF023eb9E2C91CF7; // Quickstart Beta - Expert 11
        a[20] = 0xF4a75F476801B3fBB2e7093aCDcc3576593Cc1fc; // Quickstart Beta - Expert 12
        a[21] = 0x88eB38FF79fBa8C19943C0e5Acfa67D5876AdCC1; // Quickstart Beta - Expert 15
        a[22] = 0x6c65430515c70a3f5E62107CC301685B7D46f991; // Quickstart Beta - Expert 16
        a[23] = 0x6C6D01e8eA8f806eF0c22F0ef7ed81D868C1aB39; // Pearl Beta 6
        a[24] = 0x1430107A785C3A36a0C1FC0ee09B9631e2E72aFf; // Quickstart Beta - Expert 17
        a[25] = 0x041e679d04Fc0D4f75Eb937Dea729Df09a58e454; // Quickstart Beta - Expert 18
        a[26] = 0x9d6e7aB0B5B48aE5c146936147C639fEf4575231; // MarketPlace Demand Alpha 1
        a[27] = 0x9fb17E549FefcCA630dd92Ea143703CeE4Ea4340; // MarketPlace Demand Alpha 2
        a[28] = 0xCAbD0C941E54147D40644CF7DA7e36d70DF46f44; // MarketPlace Supply Alpha
        a[29] = 0xAb10188207Ea030555f53C8A84339A92f473aa5e; // Pearl Beta Mech Marketplace
        a[30] = 0x8d7bE092d154b01d404f1aCCFA22Cef98C613B5D; // Pearl Beta Mech Marketplace II
        a[31] = 0xdB9E2713c3dA3C403F2eA6E570eB978b00304e9E; // Quickstart Beta Mech MarketPlace - Expert 1
        a[32] = 0x1E90522b45c771DCF5f79645B9e96551d2ECaF62; // Quickstart Beta Mech MarketPlace - Expert 2
        a[33] = 0x9D00A0551F20979080d3762005C9B74D7Aa77b85; // Pearl Beta Mech Marketplace III
        a[34] = 0xE2f80659dB1069f3B6a08af1A62064190c119543; // Pearl Beta Mech MarketPlace IV
        a[35] = 0x75EECA6207be98cAc3fDE8a20eCd7B01e50b3472; // Quickstart Beta Mech MarketPlace - Expert 3
        a[36] = 0x9c7F6103e3a72E4d1805b9C683Ea5B370Ec1a99f; // Quickstart Beta Mech MarketPlace - Expert 4
        a[37] = 0xcdC603e0Ee55Aae92519f9770f214b2Be4967f7d; // Quickstart Beta Mech MarketPlace - Expert 5
        a[38] = 0x22D6cd3d587D8391C3aAE83a783f26c67ab54A85; // Quickstart Beta Mech MarketPlace - Expert 6
        a[39] = 0xaaEcdf4d0CBd6Ca0622892Ac6044472f3912A5f3; // Quickstart Beta Mech MarketPlace - Expert 7
        a[40] = 0x168aED532a0CD8868c22Fc77937Af78b363652B1; // Quickstart Beta Mech MarketPlace - Expert 8
        a[41] = 0x705ad5d375c8512084Abf505a4e2bde65e8cd82f; // OneSoul Staking
        a[42] = 0xE23f0358F7062bfc5E3Ca8F677D5D6D530672F9e; // OneSoul Staking test1
        a[43] = 0xe962DD85866F41F008bA5edf0F92583460E4F935; // Supafund Agent test
        a[44] = 0x0a0a94b09438b34d9281683161782DE66a681a63; // Supafund Agent
        a[45] = 0x2540Ea7b11a557957a913E7Ef314A9aF28472c08; // Supafund Agent test 2
        a[46] = 0x2da9Ae6F0C5E9BA561c1f92f265BbE80D753A538; // (no metadata name)
        a[47] = 0xdDa9cD214F12e7C2D58E871404A0A3B1177065C8; // Quickstart Beta Mech MarketPlace - Expert 9
        a[48] = 0x53a38655B4e659eF4C7F88A26fbF5c67932C7156; // Quickstart Beta Mech MarketPlace - Expert 10
        a[49] = 0x8f45b95d5BF34E05F753B25df1fdf84625F8C674; // LST Beta
        a[50] = 0x22FA631064A99c43196ec5f8324b73211Ced98f9; // LST
        a[51] = 0x1eaDe40561C61fa7AcC5D816b1FC55a8d9B58519; // Quickstart Beta Mech MarketPlace - Expert 11
        a[52] = 0x99Fe6B5C9980Fc3A44b1Dc32A76Db6aDfcf4c75e; // Quickstart Beta Mech MarketPlace - Expert 12
        a[53] = 0x7D9CAB87F8A805d4882D07aAc3fC875224EC9885; // Mech Service - Mech Marketplace
        a[54] = 0x1F81cF353051dAA8919d1777c58b667025794dDc; // Quickstart Beta Mech MarketPlace - Expert 13
        a[55] = 0x536D04dBD9A2310152a0D2d8D18daDFCA8Bb26b0; // Pearl Beta Mech Marketplace V
        a[56] = 0xac3Ed39D18d9C951BD2e7F0024114849C0a25295; // Pearl Beta Mech Marketplace VI
        a[57] = 0xB2303F9913f11131A74F4b05099Ced2043cc72C4; // Pearl Beta Mech Marketplace VII
        a[58] = 0x12bdd401Ac300482f4017C64c6c930ee40424c08; // Pearl Beta Mech Marketplace VIII
        a[59] = 0x1E215da0541B4a77a66e21F17413A877B84Ab129; // Omenstrat I
        a[60] = 0xC2BbfC0d2F5a341DcdCc9f3B78FAF7B04f0244ff; // Omenstrat II
        a[61] = 0xABD4f159a088E7f18FEE8241cF9367f1d746780f; // Omenstrat III
        a[62] = 0xc9940B9dACA9FDf1B0cD6dE8e3D25ddDC8C9fd0D; // Omenstrat IV
        a[63] = 0x93aAA7155942700cad74c250263fB2D0c6F72B27; // Omenstrat V
        a[64] = 0xB7ab6F7e6993Df1f0c6A9B177B169Faf4b0C9CCa; // Omenstrat VI
        a[65] = 0xB801FD1728Eef27418FE03720b1FF3E769F35152; // Omenstrat VII
    }

    function _polygonInstances() internal pure returns (address[] memory a) {
        a = new address[](15);
        a[0] = 0x22D58680F643333F93205B956a4Aa1dC203a16Ad; // Polymarket Beta - II
        a[1] = 0xf7F371f2E72E326d42323562a14ED01fF5a53D12; // Polystrat VI
        a[2] = 0x8887C2852986e7cbaC99B6065fFe53074A6BCC26; // Polymarket Alpha - III
        a[3] = 0x12b7a041531f7011De8f96bbc6cEBBAA86545516; // Polystrat I
        a[4] = 0x7dbF10769CA7528ec9aA440b668C716Caf08e7EA; // Polystrat III
        a[5] = 0x9F1936f6afB5EAaA2220032Cf5e265F2Cc9511Cc; // Polymarket Beta - I
        a[6] = 0xa7FB35ec6f04994C156254e7c30F3f31Fad2E9f8; // Polymarket Alpha - I
        a[7] = 0x25a13AC34D77c46d9DFCCA59AF11377569867414; // Polymarket Alpha - I
        a[8] = 0x35C9C87a8caD9B7fd9d367Eb4Fd287365688E000; // Polystrat I
        a[9] = 0x2DAF68266730875C37360bAbF4bAF5B6cb9d84c1; // Polymarket Alpha - II
        a[10] = 0xb7D3Bad3a08889838096b4B583fA6785c614d0a5; // Polystrat IV
        a[11] = 0xD7F69649691039E86F15153c7BD567aA0049d122; // Polystrat II
        a[12] = 0x3aE11E2dd9a055af3dA61Ae2e36515D1612d7D93; // MarketPlace Supply Alpha
        a[13] = 0xBC8B915d05163935460eA9c334B0606d9652211f; // Polymarket Alpha - III
        a[14] = 0x4c367f1Df1e16263d55A896c0909cCa7333D835F; // Polystrat V
    }

    function _optimismInstances() internal pure returns (address[] memory a) {
        a = new address[](8);
        a[0] = 0xCDA7deEf16f6b1BfC1bB5C89B7E4FAa91D9ebF7b; // Optimus I
        a[1] = 0xBB375C8d8517e6956AF7044Fe676F2100505624f; // MarketPlace Supply Alpha
        a[2] = 0x6891Cf116f9a3bDbD1e89413118eF81F69D298C3; // Optimus Alpha IV
        a[3] = 0x0f69f35652B1acdbD769049334f1AC580927E139; // Optimus Alpha III
        a[4] = 0x746281b8fbDbd008729Dc9382392810F771B1BfD; // Optimus II
        a[5] = 0xBCA056952D2A7a8dD4A002079219807CFDF9fd29; // Optimus Alpha II
        a[6] = 0x5a4317A5695aD6E86744eFC824414cF899f07C68; // Optimus III
        a[7] = 0x88996bbdE7f982D93214881756840cE2c77C4992; // Optimus Alpha
    }

    function _baseInstances() internal pure returns (address[] memory a) {
        a = new address[](55);
        a[0] = 0x8976ab7Da0658293aE04af69D344dCA0f5EA6D61; // Contribute Alpha
        a[1] = 0x95146Adf659f455f300D7521B3b62A3b6c4aBA1F; // Contribute Alpha
        a[2] = 0x2C8a5aC7B431ce04a037747519BA475884BCe2Fb; // Contribute Alpha 2
        a[3] = 0x708E511d5fcB3bd5a5d42F42aA9a69EC5B0Ee2E8; // Contribute Alpha 3
        a[4] = 0x06702A05312091013FdB50C8b60B98ca30762931; // MemeBase Alpha
        a[5] = 0xc653622FD75026a020995a1d8c8651316cBBc4dA; // MemeBase Alpha II
        a[6] = 0x6011E09e7c095e76980b22498d69dF18EB62BeD8; // MemeBase Beta I
        a[7] = 0xfb7669c3AdF673b3A545Fa5acd987dbfdA805e22; // MemeBase Beta II
        a[8] = 0xCA61633b03c54F64b6A7F1f9A9C0A6Feb231Cc4D; // MemeBase Beta III
        a[9] = 0xe2E68dDafbdC0Ae48E39cDd1E778298e9d865cF4; // Contribute Beta I
        a[10] = 0x6Ce93E724606c365Fc882D4D6dfb4A0a35fE2387; // Contribute Beta II
        a[11] = 0x28877FFc6583170a4C9eD0121fc3195d06fd3A26; // Contribute Beta III
        a[12] = 0x38Eb3838Dab06932E7E1E965c6F922aDfE494b88; // MarketPlace Demand Alpha 1
        a[13] = 0xBE6E12364B549622395999dB0dB53f163994D7AF; // MarketPlace Demand Alpha 2
        a[14] = 0xB14Cd66c6c601230EA79fa7Cc072E5E0C2F3A756; // MarketPlace Supply Alpha
        a[15] = 0x2585e63df7BD9De8e058884D496658a030b5c6ce; // Agents.fun 1
        a[16] = 0x26FA75ef9Ccaa60E58260226A71e9d07564C01bF; // Agents.fun 2
        a[17] = 0x4D4233EBF0473Ca8f34d105A6256A2389176F0Ce; // Agents.fun 3
        a[18] = 0x9f6198B77bc1DE493a00a8107878114fe427d593; // Onesoul test1
        a[19] = 0x57cBcC560304c40f63E4Fb795B92D472B8Efcc5C; // Onesoul test1
        a[20] = 0x9cb8cf78144Ed6aB415334bFeb9dfEE9B9b9E9B1; // OneSoul test
        a[21] = 0x3df71a3D147395025B0aBBcD85eD13c2b09374c7; // test 1 soul
        a[22] = 0xcd5a55E23d9b5596E180178CAc2da3fdE6679211; // Test1
        a[23] = 0x44d5c0147568fF035838B217b1c2102A0CC2b923; // Mindshare TESTING
        a[24] = 0x3f281B8Dc48B4D6618ae8fa8A4E4305FB049AA2e; // Olas Test
        a[25] = 0x7be03968b8764348d02AAeFEA0cDEcd29344bc0D; // OneSoul Dating Agent Staking
        a[26] = 0x5FA85b4CC19D9C25c6a35847F5824C4991c6E854; // QuorumAgentStaker
        a[27] = 0x69f979e61095353cE96d9B257F7AD18B8922a4a8; // QuorumAgentStakerv2
        a[28] = 0x2C402f9CeC38e1f996949295fceAD0c30CEb6622; // QuorumAgentStakerv3
        a[29] = 0x8b8a86A056D3145Ec2ecc30FB52C3aF2e6daB7C5; // Mindshare TESTING
        a[30] = 0xeF662b5266db0AeFe55554c50cA6Ad25c1DA16fb; // QuorumAgentStakerv4
        a[31] = 0xC29D2594dbf14e884Bd9694F26C528CD31aB8fd4; // QuorumAgentStakerv5
        a[32] = 0x93Ec3beEb1CCd86e32F7C1473A3ED2F1542d622c; // Pett.AI Agent Staking Contract
        a[33] = 0x3d4C723c6a93b2e463a4ea0a6b4e74a55E556B43; // QuorumAgentStakerv6
        a[34] = 0xd5EB32932e002b5FA19cD86ED61655a733B1eCe8; // Pett.AI Agent Staking Contract
        a[35] = 0x9C36f1E1Bb182e1BFDA961b7051CdD8e00bFE046; // OneSoul Dating Agent Staking
        a[36] = 0x31183503be52391844594b4B587F0e764eB3956E; // Pett.AI Agent Staking Contract
        a[37] = 0xa0681D824492F9070B7cEFf58fE0ffD189E3e0dE; // OneSoul Dating Agent Staking
        a[38] = 0x637D52d57DF450DD11C850F0e985a4C7c226E12a; // OneSoul Dating Agent Staking
        a[39] = 0xb93607d2173f847a18567809dB51345d4EA38bAd; // Agents.fun 4
        a[40] = 0xEA15F76D7316B09b3f89613e32d3B780619d61e2; // Pett.AI Agent Staking Contract 2
        a[41] = 0xFA0ca3935758cB81D35A8F1395b9Eb5a596ce301; // Pett.AI Agent Staking Contract
        a[42] = 0x00D544c10BDC0E9b0a71CeAF52C1342BB8f21c1D; // Pett.AI Agent Staking Contract 2
        a[43] = 0xB55bD525d0d2316A3050E13fC3582d25D0F2ac07; // (no metadata name)
        a[44] = 0xe12c5D5499dB78DD4467a951F1a96eCcD50FAc59; // (no metadata name)
        a[45] = 0xDaF824D33270DE8C74Ed15Af6C0e8b0809db80c4; // (no metadata name)
        a[46] = 0x0dfaFbf570e9E813507aAE18aA08dFbA0aBc5139; // (no metadata name)
        a[47] = 0x4D804a665097855b1158CD8045A819ee9fD0e540; // OneSoul Dating Agent Staking
        a[48] = 0xc279Cf9Fc8DD0c4A58227ef1189cbb3f0f575F40; // OneSoul Dating Agent Staking
        a[49] = 0x66A92CDa5B319DCCcAC6c1cECbb690CA3Fb59488; // (no metadata name)
        a[50] = 0x51c5f4982B9b0B3c0482678f5847EA6228Cc8E54; // (no metadata name)
        a[51] = 0x0fB55CEf7B12B76ea52900325461a5443F51B43F; // Basius I
        a[52] = 0x728ca3b024Ba4c273695Df6e45e79DB675B8c756; // Basius II
        a[53] = 0x9593C4524DF86f46935aa0eC996B4ccBe71c8234; // Basius III
        a[54] = 0x98B92A0ef4967CBcD7cA6fffFF0A605dC48720A8; // (no metadata name)
    }

    function _celoInstances() internal pure returns (address[] memory a) {
        a = new address[](3);
        a[0] = 0xf39cd0eE4C502Df7D26F28cFAdd579724A3CFCe8; // MemeCelo Alpha
        a[1] = 0x6cc3A0d25E2AC7D8fF119Ef92d5523259C6DC821; // MarketPlace Supply Alpha
        a[2] = 0x95D12D193d466237Bc1E92a1a7756e4264f574AB; // MemeCelo Alpha II
    }

    function _modeInstances() internal pure returns (address[] memory a) {
        a = new address[](7);
        a[0] = 0x5fc25f50E96857373C64dC0eDb1AbCBEd4587e91; // Optimus Alpha
        a[1] = 0x534C0A05B6d4d28d5f3630D6D74857B253cf8332; // Modius Alpha
        a[2] = 0xeC013E68FE4B5734643499887941eC197fd757D0; // Modius Alpha II
        a[3] = 0x9034D0413D122015710f1744A19eFb1d7c2CEB13; // Modius Alpha III
        a[4] = 0x8BcAdb2c291C159F9385964e5eD95a9887302862; // Modius Alpha IV
        a[5] = 0xA008F200a4EBa119d25a19C8E100751A6da1f52C; // Modius Alpha V
        a[6] = 0xeD8CDed731b34c90BDaf5F6e9d9035433cF73689; // Modius Alpha VI
    }

    function _arbitrumInstances() internal pure returns (address[] memory a) {
        a = new address[](1);
        a[0] = 0x646EcBE31DF12D17a949d65764187408f6bb095d; // MarketPlace Supply Alpha
    }

    function instances(uint256 chainId) public pure returns (address[] memory) {
        if (chainId == 1) return _ethereumInstances();
        if (chainId == 100) return _gnosisInstances();
        if (chainId == 137) return _polygonInstances();
        if (chainId == 10) return _optimismInstances();
        if (chainId == 8453) return _baseInstances();
        if (chainId == 42220) return _celoInstances();
        if (chainId == 34443) return _modeInstances();
        if (chainId == 42161) return _arbitrumInstances();
        return new address[](0); // Robinhood: nothing to remove
    }

    // ================= call lists and bridge wrappers =================
    function chainCalls(uint256 chainId) public pure returns (Call[] memory cs) {
        address[] memory a = instances(chainId);
        cs = new Call[](a.length + 1);
        cs[0] = Call(stakingVerifier(chainId), abi.encodeWithSignature(
            "changeStakingLimits(uint256,uint256,uint256,uint256)", LIM_MIN_DEP, LIM_TIME_EMIS, LIM_NUM_SVC, LIM_APY));
        for (uint256 i; i < a.length; ++i) {
            cs[i + 1] = Call(stakingFactory(chainId), abi.encodeWithSignature("removeInstance(address)", a[i]));
        }
    }
    // Packed buffer the mediators unpack: (target, uint96 value, uint32 len, data).
    function packAll(Call[] memory cs) public pure returns (bytes memory out) {
        for (uint256 i; i < cs.length; ++i) {
            out = bytes.concat(out, abi.encodePacked(cs[i].target, uint96(0), uint32(cs[i].data.length), cs[i].data));
        }
    }
    function _gnosis() internal pure returns (bytes memory) {
        bytes memory inner = abi.encodeWithSignature("processMessageFromForeign(bytes)", packAll(chainCalls(100)));
        return abi.encodeWithSignature("requireToPassMessage(address,bytes,uint256)", GNOSIS_MEDIATOR, inner, AMB_GAS);
    }
    function _polygon() internal pure returns (bytes memory) {
        return abi.encodeWithSignature("sendMessageToChild(address,bytes)", FX_TUNNEL, packAll(chainCalls(137)));
    }
    function _op(address messenger, uint256 chainId) internal pure returns (bytes memory) {
        bytes memory inner = abi.encodeWithSignature("processMessageFromSource(bytes)", packAll(chainCalls(chainId)));
        return abi.encodeWithSignature("sendMessage(address,bytes,uint32)", messenger, inner, OP_MIN_GAS);
    }
    function _submissionCost(uint256 dataLen) internal pure returns (uint256) {
        return (1400 + 6 * dataLen) * ARB_BASEFEE_CEILING;
    }
    function _ticketValue(Call memory c) internal pure returns (uint256) {
        return _submissionCost(c.data.length) + ARB_GAS_LIMIT * ARB_MAX_FEE_PER_GAS;
    }
    function _ticket(Call memory c) internal pure returns (bytes memory) {
        return abi.encodeWithSignature(
            "createRetryableTicket(address,uint256,uint256,address,address,uint256,uint256,bytes)",
            c.target, uint256(0), _submissionCost(c.data.length), TL_ALIAS, TL_ALIAS, ARB_GAS_LIMIT, ARB_MAX_FEE_PER_GAS, c.data);
    }

    // ================= assembly =================
    function buildProposal()
        public
        pure
        returns (address[] memory targets, uint256[] memory values, bytes[] memory calldatas, string memory description)
    {
        Call[] memory eth = chainCalls(1);
        Call[] memory arb = chainCalls(42161);
        Call[] memory rh = chainCalls(4663);
        uint256 n = 2 + eth.length + 6 + arb.length + rh.length;
        targets = new address[](n);
        values = new uint256[](n);
        calldatas = new bytes[](n);

        targets[0] = VOTE_WEIGHTING;
        calldatas[0] = abi.encodeWithSignature(
            "removeNominee(bytes32,uint256)", bytes32(uint256(uint160(NOMINEE))), NOMINEE_CHAIN_ID);
        targets[1] = TOKENOMICS;
        calldatas[1] = abi.encodeWithSignature(
            "changeStakingParams(uint256,uint256)", MAX_STAKING_INCENTIVE, MIN_STAKING_WEIGHT);

        uint256 k = 2;
        for (uint256 i; i < eth.length; ++i) { targets[k] = eth[i].target; calldatas[k] = eth[i].data; ++k; }

        targets[k] = AMB_FOREIGN;    calldatas[k] = _gnosis();                      ++k;
        targets[k] = FX_ROOT;        calldatas[k] = _polygon();                     ++k;
        targets[k] = OPTIMISM_L1CDM; calldatas[k] = _op(OPTIMISM_MESSENGER, 10);    ++k;
        targets[k] = BASE_L1CDM;     calldatas[k] = _op(BASE_MESSENGER, 8453);      ++k;
        targets[k] = CELO_L1CDM;     calldatas[k] = _op(CELO_MESSENGER, 42220);     ++k;
        targets[k] = MODE_L1CDM;     calldatas[k] = _op(MODE_MESSENGER, 34443);     ++k;

        for (uint256 i; i < arb.length; ++i) { targets[k] = ARBITRUM_INBOX; values[k] = _ticketValue(arb[i]); calldatas[k] = _ticket(arb[i]); ++k; }
        for (uint256 i; i < rh.length; ++i) { targets[k] = ROBINHOOD_INBOX; values[k] = _ticketValue(rh[i]); calldatas[k] = _ticket(rh[i]); ++k; }

        description = DESCRIPTION;
    }

    function run() external pure {
        (address[] memory targets, uint256[] memory values, bytes[] memory calldatas, string memory description) = buildProposal();
        console2.log("entries:", targets.length);
        uint256 total;
        for (uint256 i; i < targets.length; ++i) {
            console2.log("---- entry", i);
            console2.log("target", targets[i]);
            console2.log("value ", values[i]);
            console2.logBytes(calldatas[i]);
            total += values[i];
        }
        console2.log("total ETH value (wei):", total);
        bytes32 descHash = keccak256(bytes(description));
        console2.log("descriptionHash:");
        console2.logBytes32(descHash);
        console2.log("proposalId:");
        console2.logBytes32(keccak256(abi.encode(targets, values, calldatas, descHash)));
    }
}
