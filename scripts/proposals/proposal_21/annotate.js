/*global process, __dirname*/
// Generates a self-contained, collapsible HTML breakdown of proposal 21.
// It DECODES the authoritative calldata produced by the Forge builder (calldata.json), so the
// artifact cannot drift from what is voted.
//
// Usage (from repo root):
//   forge script scripts/proposals/proposal_21/Proposal21.s.sol:Proposal21 --sig "run()" > /tmp/run.txt
//   # (calldata.json already committed; regenerate it from the entry blocks if the builder changes)
//   node scripts/proposals/proposal_21/annotate.js "Proposal 21 — staking parameters and factory maintenance"
// Writes proposal_21.html next to this script.

const fs = require("fs");
const path = require("path");
const { ethers } = require("ethers");

const abi = ethers.utils.defaultAbiCoder;
const lc = (a) => (a || "").toLowerCase();

// Labels are keyed by chain, because one address can hold different contracts on different chains.
// Names of staking contracts are their on-chain metadata names.
const ADDR = {
    "1:0xe8748e2ce2a4621425499bd26aa8ef95cf0c0730": "VoteWeighting (Ethereum)",
    "1:0xc096362fa6f4a4b1a9ea68b1043416f3381ce300": "Tokenomics (Ethereum)",
    "1:0x4c36d2919e407f0cc2ee3c993ccf8ac26d9ce64e": "AMB foreign bridge → Gnosis (Ethereum)",
    "1:0xfe5e5d361b2ad62c541bab87c45a0b9b018389a2": "FxRoot → Polygon (Ethereum)",
    "1:0x25ace71c97b33cc4729cf772ae268934f7ab5fa1": "L1CrossDomainMessenger → Optimism (Ethereum)",
    "1:0x866e82a600a1414e583f7f13623f1ac5d58b0afa": "L1CrossDomainMessenger → Base (Ethereum)",
    "1:0x1ac1181fc4e4f877963680587aeaa2c90d7ebb95": "L1CrossDomainMessenger → Celo (Ethereum)",
    "1:0x95bdca6c8edeb69c98bd5bd17660bacef1298a6f": "L1CrossDomainMessenger → Mode (Ethereum)",
    "1:0x4dbd4fc535ac27206064b68ffcf827b0a60bab3f": "Delayed Inbox → Arbitrum (Ethereum)",
    "1:0x1a07cc4bd17e0118bdb54d70990d2158abad7a2d": "Delayed Inbox → Robinhood (Ethereum)",
    "1:0x4503b79d468e81ad2d4bd6db991810da269ba777": "StakingVerifier (Ethereum)",
    "1:0xebdde456ea288b49f7d5975e7659ba1ccf607efc": "StakingFactory (Ethereum)",
    "100:0x1d59dade4faea7771ec7221420012d413175404c": "StakingVerifier (Gnosis)",
    "100:0xb0228ca253a88bc8eb4ca70bcac8f87b381f4700": "StakingFactory (Gnosis)",
    "137:0x8bc0a5c5b1612a16983b01ecd7ae130e728390cb": "StakingVerifier (Polygon)",
    "137:0x46c0d07f55d4f9b5eed2fc9680b5953e5fd7b461": "StakingFactory (Polygon)",
    "10:0x526e064cb694e8f5b7db299158e17f33055b3943": "StakingVerifier (Optimism)",
    "10:0xa45e64d13a30a51b91ae0eb182e88a40e9b18ed8": "StakingFactory (Optimism)",
    "8453:0x10c5525f77f13b28f42c5626240c001c2d57cad4": "StakingVerifier (Base)",
    "8453:0x1cee30d08943eb58eff84dd1ab44a6ee6feff63a": "StakingFactory (Base)",
    "42220:0x4aba1cf7a39a51d75cba789f5f21cf4882162519": "StakingVerifier (Celo)",
    "42220:0x1c2cd884127b080f940b7546c1e9aaf525b1fa55": "StakingFactory (Celo)",
    "34443:0x87c511c8ae3faf0063b3f3cf9c6ab96c4aa5c60c": "StakingVerifier (Mode)",
    "34443:0x75d529fae220bc8db714f0202193726b46881b76": "StakingFactory (Mode)",
    "42161:0x7fd1f4b764fa41d19fe3f63c85d12bf64d2bbf68": "StakingVerifier (Arbitrum)",
    "42161:0xeb5638eefe289691ece01943f768edbf96258a80": "StakingFactory (Arbitrum)",
    "4663:0x75d529fae220bc8db714f0202193726b46881b76": "StakingVerifier (Robinhood)",
    "4663:0x1bd1505b711fb58c54ca3712e6bef47a133892d9": "StakingFactory (Robinhood)",
    "100:0x15bd56669f57192a97df41a2aa8f4403e9491776": "HomeMediator (Gnosis)",
    "137:0x9338b5153ae39bb89f50468e608ed9d764b755fd": "FxGovernorTunnel (Polygon)",
    "10:0x87c511c8ae3faf0063b3f3cf9c6ab96c4aa5c60c": "OptimismMessenger (Optimism)",
    "8453:0xe49cb081e8d96920c38aa7ab90cb0294ab4bc8ea": "OptimismMessenger (Base)",
    "42220:0xc14e191a64a7fb0e5790a8a0b9a58683dffce04d": "OptimismMessenger (Celo)",
    "34443:0x9338b5153ae39bb89f50468e608ed9d764b755fd": "OptimismMessenger (Mode)",
    "42161:0x4d30f68f5aa342d296d4dee4bb1cacca912da70f": "aliased Timelock (Arbitrum)",
    "4663:0x4d30f68f5aa342d296d4dee4bb1cacca912da70f": "aliased Timelock (Robinhood)",
    "8453:0x98b92a0ef4967cbcd7ca6fffff0a605dc48720a8": "staking contract (Base)",
    "1:0x5a40e2661b3ee672e945445f885f975a51a6c461": "staking contract: MarketPlace Supply Alpha",
    "100:0xef44fb0842ddef59d37f85d61a1ef492bba6135d": "staking contract: Pearl Beta",
    "100:0x389b46c259631acd6a69bde8b6cee218230bae8c": "staking contract: Quickstart Beta - Hobbyist",
    "100:0x5344b7dd311e5d3dddd46a4f71481bd7b05aaa3e": "staking contract: Quickstart Beta - Expert",
    "100:0xb964e44c126410df341ae04b13ab10a985fe3513": "staking contract: Quickstart Beta - Expert 2",
    "100:0x80fad33cadb5f53f9d29f02db97d682e8b101618": "staking contract: Quickstart Beta - Expert 3",
    "100:0x1c2f82413666d2a3fd8bc337b0268e62ddf67434": "staking contract: Pearl Beta 2",
    "100:0x238eb6993b90a978ec6aad7530d6429c949c08da": "staking contract: Quickstart Beta - Hobbyist 2",
    "100:0xdaf34ec46298b53a3d24cbcb431e84ebd23927da": "staking contract: Pearl Beta - Mech Marketplace",
    "100:0x998defafd094817ef329f6dc79c703f1cf18bc90": "staking contract: Mech Service - Mech Marketplace",
    "100:0xad9d891134443b443d7f30013c7e14fe27f2e029": "staking contract: Quickstart Beta - Expert 4",
    "100:0xe56df1e563de1b10715cb313d514af350d207212": "staking contract: Quickstart Beta - Expert 5",
    "100:0xbd59ff0522aa773cb6074ce83cd1e4a05a457bc1": "staking contract: Pearl Beta 3",
    "100:0x3052451e1eaee78e62e169afdf6288f8791f2918": "staking contract: Pearl Beta 4",
    "100:0x4abe376fda28c2f43b84884e5f822ea775dea9f4": "staking contract: Pearl Beta 5",
    "100:0x2546214aee7eea4bee7689c81231017ca231dc93": "staking contract: Quickstart Beta - Expert 6",
    "100:0xd7a3c8b975f71030135f1a66e9e23164d54ff455": "staking contract: Quickstart Beta - Expert 7",
    "100:0x356c108d49c5eebd21c84c04e9162de41933030c": "staking contract: Quickstart Beta - Expert 8",
    "100:0x17dbae44bc5618cc254055b386a29576b4f87015": "staking contract: Quickstart Beta - Expert 9",
    "100:0xb0ef657b8302bd2c74b6e6d9b2b4b39145b19c6f": "staking contract: Quickstart Beta - Expert 10",
    "100:0x3112c1613eac3dbae3d4e38cef023eb9e2c91cf7": "staking contract: Quickstart Beta - Expert 11",
    "100:0xf4a75f476801b3fbb2e7093acdcc3576593cc1fc": "staking contract: Quickstart Beta - Expert 12",
    "100:0x88eb38ff79fba8c19943c0e5acfa67d5876adcc1": "staking contract: Quickstart Beta - Expert 15",
    "100:0x6c65430515c70a3f5e62107cc301685b7d46f991": "staking contract: Quickstart Beta - Expert 16",
    "100:0x6c6d01e8ea8f806ef0c22f0ef7ed81d868c1ab39": "staking contract: Pearl Beta 6",
    "100:0x1430107a785c3a36a0c1fc0ee09b9631e2e72aff": "staking contract: Quickstart Beta - Expert 17",
    "100:0x041e679d04fc0d4f75eb937dea729df09a58e454": "staking contract: Quickstart Beta - Expert 18",
    "100:0x9d6e7ab0b5b48ae5c146936147c639fef4575231": "staking contract: MarketPlace Demand Alpha 1",
    "100:0x9fb17e549fefcca630dd92ea143703cee4ea4340": "staking contract: MarketPlace Demand Alpha 2",
    "100:0xcabd0c941e54147d40644cf7da7e36d70df46f44": "staking contract: MarketPlace Supply Alpha",
    "100:0xab10188207ea030555f53c8a84339a92f473aa5e": "staking contract: Pearl Beta Mech Marketplace",
    "100:0x8d7be092d154b01d404f1accfa22cef98c613b5d": "staking contract: Pearl Beta Mech Marketplace II",
    "100:0xdb9e2713c3da3c403f2ea6e570eb978b00304e9e": "staking contract: Quickstart Beta Mech MarketPlace - Expert 1",
    "100:0x1e90522b45c771dcf5f79645b9e96551d2ecaf62": "staking contract: Quickstart Beta Mech MarketPlace - Expert 2",
    "100:0x9d00a0551f20979080d3762005c9b74d7aa77b85": "staking contract: Pearl Beta Mech Marketplace III",
    "100:0xe2f80659db1069f3b6a08af1a62064190c119543": "staking contract: Pearl Beta Mech MarketPlace IV",
    "100:0x75eeca6207be98cac3fde8a20ecd7b01e50b3472": "staking contract: Quickstart Beta Mech MarketPlace - Expert 3",
    "100:0x9c7f6103e3a72e4d1805b9c683ea5b370ec1a99f": "staking contract: Quickstart Beta Mech MarketPlace - Expert 4",
    "100:0xcdc603e0ee55aae92519f9770f214b2be4967f7d": "staking contract: Quickstart Beta Mech MarketPlace - Expert 5",
    "100:0x22d6cd3d587d8391c3aae83a783f26c67ab54a85": "staking contract: Quickstart Beta Mech MarketPlace - Expert 6",
    "100:0xaaecdf4d0cbd6ca0622892ac6044472f3912a5f3": "staking contract: Quickstart Beta Mech MarketPlace - Expert 7",
    "100:0x168aed532a0cd8868c22fc77937af78b363652b1": "staking contract: Quickstart Beta Mech MarketPlace - Expert 8",
    "100:0x705ad5d375c8512084abf505a4e2bde65e8cd82f": "staking contract: OneSoul Staking",
    "100:0xe23f0358f7062bfc5e3ca8f677d5d6d530672f9e": "staking contract: OneSoul Staking test1",
    "100:0xe962dd85866f41f008ba5edf0f92583460e4f935": "staking contract: Supafund Agent test",
    "100:0x0a0a94b09438b34d9281683161782de66a681a63": "staking contract: Supafund Agent",
    "100:0x2540ea7b11a557957a913e7ef314a9af28472c08": "staking contract: Supafund Agent test 2",
    "100:0x2da9ae6f0c5e9ba561c1f92f265bbe80d753a538": "(no metadata name)",
    "100:0xdda9cd214f12e7c2d58e871404a0a3b1177065c8": "staking contract: Quickstart Beta Mech MarketPlace - Expert 9",
    "100:0x53a38655b4e659ef4c7f88a26fbf5c67932c7156": "staking contract: Quickstart Beta Mech MarketPlace - Expert 10",
    "100:0x8f45b95d5bf34e05f753b25df1fdf84625f8c674": "staking contract: LST Beta",
    "100:0x22fa631064a99c43196ec5f8324b73211ced98f9": "staking contract: LST",
    "100:0x1eade40561c61fa7acc5d816b1fc55a8d9b58519": "staking contract: Quickstart Beta Mech MarketPlace - Expert 11",
    "100:0x99fe6b5c9980fc3a44b1dc32a76db6adfcf4c75e": "staking contract: Quickstart Beta Mech MarketPlace - Expert 12",
    "100:0x7d9cab87f8a805d4882d07aac3fc875224ec9885": "staking contract: Mech Service - Mech Marketplace",
    "100:0x1f81cf353051daa8919d1777c58b667025794ddc": "staking contract: Quickstart Beta Mech MarketPlace - Expert 13",
    "100:0x536d04dbd9a2310152a0d2d8d18dadfca8bb26b0": "staking contract: Pearl Beta Mech Marketplace V",
    "100:0xac3ed39d18d9c951bd2e7f0024114849c0a25295": "staking contract: Pearl Beta Mech Marketplace VI",
    "100:0xb2303f9913f11131a74f4b05099ced2043cc72c4": "staking contract: Pearl Beta Mech Marketplace VII",
    "100:0x12bdd401ac300482f4017c64c6c930ee40424c08": "staking contract: Pearl Beta Mech Marketplace VIII",
    "100:0x1e215da0541b4a77a66e21f17413a877b84ab129": "staking contract: Omenstrat I",
    "100:0xc2bbfc0d2f5a341dcdcc9f3b78faf7b04f0244ff": "staking contract: Omenstrat II",
    "100:0xabd4f159a088e7f18fee8241cf9367f1d746780f": "staking contract: Omenstrat III",
    "100:0xc9940b9daca9fdf1b0cd6de8e3d25dddc8c9fd0d": "staking contract: Omenstrat IV",
    "100:0x93aaa7155942700cad74c250263fb2d0c6f72b27": "staking contract: Omenstrat V",
    "100:0xb7ab6f7e6993df1f0c6a9b177b169faf4b0c9cca": "staking contract: Omenstrat VI",
    "100:0xb801fd1728eef27418fe03720b1ff3e769f35152": "staking contract: Omenstrat VII",
    "137:0x22d58680f643333f93205b956a4aa1dc203a16ad": "staking contract: Polymarket Beta - II",
    "137:0xf7f371f2e72e326d42323562a14ed01ff5a53d12": "staking contract: Polystrat VI",
    "137:0x8887c2852986e7cbac99b6065ffe53074a6bcc26": "staking contract: Polymarket Alpha - III",
    "137:0x12b7a041531f7011de8f96bbc6cebbaa86545516": "staking contract: Polystrat I",
    "137:0x7dbf10769ca7528ec9aa440b668c716caf08e7ea": "staking contract: Polystrat III",
    "137:0x9f1936f6afb5eaaa2220032cf5e265f2cc9511cc": "staking contract: Polymarket Beta - I",
    "137:0xa7fb35ec6f04994c156254e7c30f3f31fad2e9f8": "staking contract: Polymarket Alpha - I",
    "137:0x25a13ac34d77c46d9dfcca59af11377569867414": "staking contract: Polymarket Alpha - I",
    "137:0x35c9c87a8cad9b7fd9d367eb4fd287365688e000": "staking contract: Polystrat I",
    "137:0x2daf68266730875c37360babf4baf5b6cb9d84c1": "staking contract: Polymarket Alpha - II",
    "137:0xb7d3bad3a08889838096b4b583fa6785c614d0a5": "staking contract: Polystrat IV",
    "137:0xd7f69649691039e86f15153c7bd567aa0049d122": "staking contract: Polystrat II",
    "137:0x3ae11e2dd9a055af3da61ae2e36515d1612d7d93": "staking contract: MarketPlace Supply Alpha",
    "137:0xbc8b915d05163935460ea9c334b0606d9652211f": "staking contract: Polymarket Alpha - III",
    "137:0x4c367f1df1e16263d55a896c0909cca7333d835f": "staking contract: Polystrat V",
    "10:0xcda7deef16f6b1bfc1bb5c89b7e4faa91d9ebf7b": "staking contract: Optimus I",
    "10:0xbb375c8d8517e6956af7044fe676f2100505624f": "staking contract: MarketPlace Supply Alpha",
    "10:0x6891cf116f9a3bdbd1e89413118ef81f69d298c3": "staking contract: Optimus Alpha IV",
    "10:0x0f69f35652b1acdbd769049334f1ac580927e139": "staking contract: Optimus Alpha III",
    "10:0x746281b8fbdbd008729dc9382392810f771b1bfd": "staking contract: Optimus II",
    "10:0xbca056952d2a7a8dd4a002079219807cfdf9fd29": "staking contract: Optimus Alpha II",
    "10:0x5a4317a5695ad6e86744efc824414cf899f07c68": "staking contract: Optimus III",
    "10:0x88996bbde7f982d93214881756840ce2c77c4992": "staking contract: Optimus Alpha",
    "8453:0x8976ab7da0658293ae04af69d344dca0f5ea6d61": "staking contract: Contribute Alpha",
    "8453:0x95146adf659f455f300d7521b3b62a3b6c4aba1f": "staking contract: Contribute Alpha",
    "8453:0x2c8a5ac7b431ce04a037747519ba475884bce2fb": "staking contract: Contribute Alpha 2",
    "8453:0x708e511d5fcb3bd5a5d42f42aa9a69ec5b0ee2e8": "staking contract: Contribute Alpha 3",
    "8453:0x06702a05312091013fdb50c8b60b98ca30762931": "staking contract: MemeBase Alpha",
    "8453:0xc653622fd75026a020995a1d8c8651316cbbc4da": "staking contract: MemeBase Alpha II",
    "8453:0x6011e09e7c095e76980b22498d69df18eb62bed8": "staking contract: MemeBase Beta I",
    "8453:0xfb7669c3adf673b3a545fa5acd987dbfda805e22": "staking contract: MemeBase Beta II",
    "8453:0xca61633b03c54f64b6a7f1f9a9c0a6feb231cc4d": "staking contract: MemeBase Beta III",
    "8453:0xe2e68ddafbdc0ae48e39cdd1e778298e9d865cf4": "staking contract: Contribute Beta I",
    "8453:0x6ce93e724606c365fc882d4d6dfb4a0a35fe2387": "staking contract: Contribute Beta II",
    "8453:0x28877ffc6583170a4c9ed0121fc3195d06fd3a26": "staking contract: Contribute Beta III",
    "8453:0x38eb3838dab06932e7e1e965c6f922adfe494b88": "staking contract: MarketPlace Demand Alpha 1",
    "8453:0xbe6e12364b549622395999db0db53f163994d7af": "staking contract: MarketPlace Demand Alpha 2",
    "8453:0xb14cd66c6c601230ea79fa7cc072e5e0c2f3a756": "staking contract: MarketPlace Supply Alpha",
    "8453:0x2585e63df7bd9de8e058884d496658a030b5c6ce": "staking contract: Agents.fun 1",
    "8453:0x26fa75ef9ccaa60e58260226a71e9d07564c01bf": "staking contract: Agents.fun 2",
    "8453:0x4d4233ebf0473ca8f34d105a6256a2389176f0ce": "staking contract: Agents.fun 3",
    "8453:0x9f6198b77bc1de493a00a8107878114fe427d593": "staking contract: Onesoul test1",
    "8453:0x57cbcc560304c40f63e4fb795b92d472b8efcc5c": "staking contract: Onesoul test1",
    "8453:0x9cb8cf78144ed6ab415334bfeb9dfee9b9b9e9b1": "staking contract: OneSoul test",
    "8453:0x3df71a3d147395025b0abbcd85ed13c2b09374c7": "staking contract: test 1 soul",
    "8453:0xcd5a55e23d9b5596e180178cac2da3fde6679211": "staking contract: Test1",
    "8453:0x44d5c0147568ff035838b217b1c2102a0cc2b923": "staking contract: Mindshare TESTING",
    "8453:0x3f281b8dc48b4d6618ae8fa8a4e4305fb049aa2e": "staking contract: Olas Test",
    "8453:0x7be03968b8764348d02aaefea0cdecd29344bc0d": "staking contract: OneSoul Dating Agent Staking",
    "8453:0x5fa85b4cc19d9c25c6a35847f5824c4991c6e854": "staking contract: QuorumAgentStaker",
    "8453:0x69f979e61095353ce96d9b257f7ad18b8922a4a8": "staking contract: QuorumAgentStakerv2",
    "8453:0x2c402f9cec38e1f996949295fcead0c30ceb6622": "staking contract: QuorumAgentStakerv3",
    "8453:0x8b8a86a056d3145ec2ecc30fb52c3af2e6dab7c5": "staking contract: Mindshare TESTING",
    "8453:0xef662b5266db0aefe55554c50ca6ad25c1da16fb": "staking contract: QuorumAgentStakerv4",
    "8453:0xc29d2594dbf14e884bd9694f26c528cd31ab8fd4": "staking contract: QuorumAgentStakerv5",
    "8453:0x93ec3beeb1ccd86e32f7c1473a3ed2f1542d622c": "staking contract: Pett.AI Agent Staking Contract",
    "8453:0x3d4c723c6a93b2e463a4ea0a6b4e74a55e556b43": "staking contract: QuorumAgentStakerv6",
    "8453:0xd5eb32932e002b5fa19cd86ed61655a733b1ece8": "staking contract: Pett.AI Agent Staking Contract",
    "8453:0x9c36f1e1bb182e1bfda961b7051cdd8e00bfe046": "staking contract: OneSoul Dating Agent Staking",
    "8453:0x31183503be52391844594b4b587f0e764eb3956e": "staking contract: Pett.AI Agent Staking Contract",
    "8453:0xa0681d824492f9070b7ceff58fe0ffd189e3e0de": "staking contract: OneSoul Dating Agent Staking",
    "8453:0x637d52d57df450dd11c850f0e985a4c7c226e12a": "staking contract: OneSoul Dating Agent Staking",
    "8453:0xb93607d2173f847a18567809db51345d4ea38bad": "staking contract: Agents.fun 4",
    "8453:0xea15f76d7316b09b3f89613e32d3b780619d61e2": "staking contract: Pett.AI Agent Staking Contract 2",
    "8453:0xfa0ca3935758cb81d35a8f1395b9eb5a596ce301": "staking contract: Pett.AI Agent Staking Contract",
    "8453:0x00d544c10bdc0e9b0a71ceaf52c1342bb8f21c1d": "staking contract: Pett.AI Agent Staking Contract 2",
    "8453:0xb55bd525d0d2316a3050e13fc3582d25d0f2ac07": "(no metadata name)",
    "8453:0xe12c5d5499db78dd4467a951f1a96eccd50fac59": "(no metadata name)",
    "8453:0xdaf824d33270de8c74ed15af6c0e8b0809db80c4": "(no metadata name)",
    "8453:0x0dfafbf570e9e813507aae18aa08dfba0abc5139": "(no metadata name)",
    "8453:0x4d804a665097855b1158cd8045a819ee9fd0e540": "staking contract: OneSoul Dating Agent Staking",
    "8453:0xc279cf9fc8dd0c4a58227ef1189cbb3f0f575f40": "staking contract: OneSoul Dating Agent Staking",
    "8453:0x66a92cda5b319dcccac6c1cecbb690ca3fb59488": "(no metadata name)",
    "8453:0x51c5f4982b9b0b3c0482678f5847ea6228cc8e54": "(no metadata name)",
    "8453:0x0fb55cef7b12b76ea52900325461a5443f51b43f": "staking contract: Basius I",
    "8453:0x728ca3b024ba4c273695df6e45e79db675b8c756": "staking contract: Basius II",
    "8453:0x9593c4524df86f46935aa0ec996b4ccbe71c8234": "staking contract: Basius III",
    "42220:0xf39cd0ee4c502df7d26f28cfadd579724a3cfce8": "staking contract: MemeCelo Alpha",
    "42220:0x6cc3a0d25e2ac7d8ff119ef92d5523259c6dc821": "staking contract: MarketPlace Supply Alpha",
    "42220:0x95d12d193d466237bc1e92a1a7756e4264f574ab": "staking contract: MemeCelo Alpha II",
    "34443:0x5fc25f50e96857373c64dc0edb1abcbed4587e91": "staking contract: Optimus Alpha",
    "34443:0x534c0a05b6d4d28d5f3630d6d74857b253cf8332": "staking contract: Modius Alpha",
    "34443:0xec013e68fe4b5734643499887941ec197fd757d0": "staking contract: Modius Alpha II",
    "34443:0x9034d0413d122015710f1744a19efb1d7c2ceb13": "staking contract: Modius Alpha III",
    "34443:0x8bcadb2c291c159f9385964e5ed95a9887302862": "staking contract: Modius Alpha IV",
    "34443:0xa008f200a4eba119d25a19c8e100751a6da1f52c": "staking contract: Modius Alpha V",
    "34443:0xed8cded731b34c90bdaf5f6e9d9035433cf73689": "staking contract: Modius Alpha VI",
    "42161:0x646ecbe31df12d17a949d65764187408f6bb095d": "staking contract: MarketPlace Supply Alpha"
};

const SELSIG = {};
const SEL_PMF = "0xcd9e30d9"; // processMessageFromForeign(bytes)  (Gnosis HomeMediator)
const SEL_PMS = "0xd3042d2b"; // processMessageFromSource(bytes)   (OptimismMessenger)
for (const sig of [
    "removeNominee(bytes32,uint256)",
    "changeStakingParams(uint256,uint256)",
    "changeStakingLimits(uint256,uint256,uint256,uint256)",
    "removeInstance(address)",
    "requireToPassMessage(address,bytes,uint256)",
    "sendMessageToChild(address,bytes)",
    "sendMessage(address,bytes,uint32)",
    "createRetryableTicket(address,uint256,uint256,address,address,uint256,uint256,bytes)",
]) SELSIG[ethers.utils.id(sig).slice(0, 10)] = sig;
// L1 bridge entrypoint -> destination chain
const DEST = {
    "0x4c36d2919e407f0cc2ee3c993ccf8ac26d9ce64e": 100,
    "0xfe5e5d361b2ad62c541bab87c45a0b9b018389a2": 137,
    "0x25ace71c97b33cc4729cf772ae268934f7ab5fa1": 10,
    "0x866e82a600a1414e583f7f13623f1ac5d58b0afa": 8453,
    "0x1ac1181fc4e4f877963680587aeaa2c90d7ebb95": 42220,
    "0x95bdca6c8edeb69c98bd5bd17660bacef1298a6f": 34443,
    "0x4dbd4fc535ac27206064b68ffcf827b0a60bab3f": 42161,
    "0x1a07cc4bd17e0118bdb54d70990d2158abad7a2d": 4663,
};
const EXPLORER = {
    1: "https://etherscan.io/address/",
    100: "https://gnosisscan.io/address/",
    137: "https://polygonscan.com/address/",
    10: "https://optimistic.etherscan.io/address/",
    8453: "https://basescan.org/address/",
    42220: "https://celoscan.io/address/",
    34443: "https://explorer.mode.network/address/",
    42161: "https://arbiscan.io/address/",
};
const CHAIN_NAME = {"1": "Ethereum", "100": "Gnosis", "137": "Polygon", "10": "Optimism", "8453": "Base", "42220": "Celo", "34443": "Mode", "42161": "Arbitrum", "4663": "Robinhood"};
const olas = (v) => ethers.utils.formatEther(v);

// Unpack the mediator multicall buffer: concatenated (target[20] | value[uint96=12] | len[uint32=4] | data[len]).
function unpackMulticall(hex) {
    const b = hex.replace(/^0x/, "");
    const calls = [];
    let off = 0;
    while (off + 72 <= b.length) {
        const target = "0x" + b.slice(off, off + 40); off += 40;
        const value = BigInt("0x" + b.slice(off, off + 24)); off += 24;
        const len = parseInt(b.slice(off, off + 8), 16); off += 8;
        const data = "0x" + b.slice(off, off + len * 2); off += len * 2;
        calls.push({ target, value, data });
    }
    return calls;
}
// Decode one final call (direct or bridged) into rows.
function decodeCall(target, data, chain) {
    const sig = SELSIG[data.slice(0, 10)];
    const args = "0x" + data.slice(10);
    if (sig === "removeInstance(address)") {
        return [["removeInstance", addrSpan(abi.decode(["address"], args)[0], chain)]];
    }
    if (sig === "changeStakingLimits(uint256,uint256,uint256,uint256)") {
        const [dep, time, num, rate] = abi.decode(["uint256", "uint256", "uint256", "uint256"], args);
        return [
            ["staking verifier", addrSpan(target, chain)],
            ["minStakingDepositLimit", `<span class="val">${olas(dep)} OLAS</span> <span class="lbl">// from 10000.0</span>`],
            ["timeForEmissionsLimit", `<span class="val">${time}</span> <span class="lbl">// unchanged</span>`],
            ["numServicesLimit", `<span class="val">${num}</span> <span class="lbl">// unchanged</span>`],
            ["apyLimit", `<span class="val">${rate}</span> <span class="lbl">// from 3000000000000000000</span>`],
        ];
    }
    if (sig === "removeNominee(bytes32,uint256)") {
        const [account, id] = abi.decode(["bytes32", "uint256"], args);
        return [["nominee", addrSpan(ethers.utils.getAddress("0x" + account.slice(26)), Number(id))], ["chainId", `<span class="val">${id}</span>`]];
    }
    if (sig === "changeStakingParams(uint256,uint256)") {
        const [max, min] = abi.decode(["uint256", "uint256"], args);
        return [
            ["maxStakingIncentive", `<span class="val">${olas(max)} OLAS</span> <span class="lbl">// from 60000.0</span>`],
            ["minStakingWeight", `<span class="val">${min}</span> <span class="lbl">// basis points, unchanged</span>`],
        ];
    }
    return [["inner call", `<span class="warn">unexpected selector ${esc(data.slice(0, 10))} — verify</span>`]];
}
// Unwrap a bridged entry down to its final calls.
function decodeBridged(sig, target, calldata) {
    const chain = DEST[lc(target)];
    const args = "0x" + calldata.slice(10);
    const rows = [];
    let packed;
    if (sig.startsWith("createRetryableTicket")) {
        const [to, , sub, refund, , gas, fee, data] = abi.decode(sig.slice(sig.indexOf("(") + 1, -1).split(","), args);
        rows.push(["destination", CHAIN_NAME[chain]], ["ticket target", addrSpan(to, chain)], ["refund address", addrSpan(refund, chain)]);
        rows.push(["submission cost", `<span class="val">${sub}</span> wei`], ["gas limit / max fee", `<span class="val">${gas} / ${fee}</span>`]);
        return rows.concat(decodeCall(to, data, chain));
    }
    if (sig.startsWith("sendMessageToChild")) {
        const [tunnel, pk] = abi.decode(["address", "bytes"], args);
        rows.push(["destination", CHAIN_NAME[chain]], ["mediator", addrSpan(tunnel, chain)]);
        packed = pk;
    } else {
        const [mediator, inner, gas] = abi.decode(sig.slice(sig.indexOf("(") + 1, -1).split(","), args);
        rows.push(["destination", CHAIN_NAME[chain]], ["mediator", addrSpan(mediator, chain)], ["bridge gas", `<span class="val">${gas}</span>`]);
        const want = chain === 100 ? SEL_PMF : SEL_PMS;
        if (inner.slice(0, 10) !== want) rows.push(["inner", "<span class=\"warn\">unexpected mediator selector</span>"]);
        [packed] = abi.decode(["bytes"], "0x" + inner.slice(10));
    }
    const calls = unpackMulticall(packed);
    const removals = calls.filter((c) => SELSIG[c.data.slice(0, 10)] === "removeInstance(address)");
    for (const r of removals) if (lc(r.target) !== lc(removals[0].target)) throw new Error("mixed factories");
    rows.push(["inner calls", `<span class="val">${calls.length}</span>`], ["staking factory", addrSpan(removals[0].target, chain)]);
    for (const c of calls) {
        if (c.value !== 0n) throw new Error("unexpected inner value");
        for (const r of decodeCall(c.target, c.data, chain)) rows.push(r);
    }
    return rows;
}

const esc = (s) => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
const addrSpan = (a, chain = 1) => {
    const e = ADDR[chain + ":" + lc(a)];
    const lbl = e
        ? ` <span class="lbl">// ${esc(e)}</span>`
        : " <span class=\"warn\">// UNLABELLED — verify before voting</span>";
    if (!EXPLORER[chain]) return `<span class="addr">${esc(a)}</span>${lbl}`;
    return `<a class="addr" href="${EXPLORER[chain] + a}" target="_blank" rel="noopener">${esc(a)}</a>${lbl}`;
};

function decodeEntry(e) {
    const sel = e.calldata.slice(0, 10);
    const sig = SELSIG[sel];
    if (!sig) return { sel, sig: null, rows: [[`<span class="warn">UNKNOWN SELECTOR ${esc(sel)} — do not vote until identified</span>`, ""]] };
    return { sel, sig, rows: DEST[lc(e.target)] ? decodeBridged(sig, e.target, e.calldata) : decodeCall(e.target, e.calldata, 1) };
}

const title = process.argv[2] || "Proposal 21 — staking parameters and factory maintenance";
const dir = __dirname;
const entries = JSON.parse(fs.readFileSync(path.join(dir, "calldata.json"), "utf8"));
const description = fs.readFileSync(path.join(dir, "description.txt"), "utf8");

const targets = entries.map((e) => e.target);
const values = entries.map((e) => e.value);
const calldatas = entries.map((e) => e.calldata);
const totalValue = values.reduce((a, v) => a.add(v), ethers.BigNumber.from(0));
const descriptionHash = ethers.utils.keccak256(ethers.utils.toUtf8Bytes(description));
const proposalId = ethers.utils.keccak256(
    abi.encode(["address[]", "uint256[]", "bytes[]", "bytes32"], [targets, values, calldatas, descriptionHash])
);

// Full propose() calldata for the Safe Transaction Builder (custom-data mode).
const GOVERNOR = "0x060D0CBdDFb0498d610E2EF55C01516B5B1251E6";
const proposeData = new ethers.utils.Interface([
    "function propose(address[] targets,uint256[] values,bytes[] calldatas,string description)",
]).encodeFunctionData("propose", [targets, values, calldatas, description]);

// A copy-exact field: the <code> holds only the value (no surrounding whitespace), and the button
// copies its textContent verbatim, so a paste into the Safe Transaction Builder carries no whitespace.
let _cid = 0;
const cp = (v, big) => {
    const id = "cp" + _cid++;
    return `<button class="cpb" data-t="${id}">copy</button> <code id="${id}"${big ? " class=\"cd\"" : ""}>${esc(v)}</code>`;
};

const body = entries
    .map((e) => {
        const d = decodeEntry(e);
        return `<details open><summary>entry ${e.index} &mdash; <code>${esc(d.sig || d.sel)}</code></summary>
<table>
<tr><th>target</th><td>${addrSpan(e.target)}</td></tr>
<tr><th>value</th><td><span class="val">${esc(e.value)}</span> wei</td></tr>
${d.rows.map(([k, v]) => `<tr><th>${esc(k)}</th><td>${v}</td></tr>`).join("\n")}
<tr><th>calldata</th><td><code class="cd">${esc(e.calldata)}</code></td></tr>
</table></details>`;
    })
    .join("\n");

let html = `<!doctype html><meta charset="utf-8"><title>${esc(title)}</title>
<style>
:root{--bg:#fff;--fg:#1a1a1a;--mut:#666;--acc:#0b5;--warnc:#b00;--line:#e3e3e3;--code:#f6f6f6}
@media(prefers-color-scheme:dark){:root{--bg:#121212;--fg:#e8e8e8;--mut:#9a9a9a;--acc:#4c9;--warnc:#f77;--line:#333;--code:#1c1c1c}}
body{background:var(--bg);color:var(--fg);font:14px/1.55 system-ui,-apple-system,"Segoe UI",sans-serif;margin:0 auto;padding:2rem 1.25rem;max-width:60rem}
h1{font-size:1.35rem;margin:0 0 .4rem}
table{border-collapse:collapse;width:100%;margin:.5rem 0 1rem}
th,td{border-bottom:1px solid var(--line);padding:.35rem .5rem;text-align:left;vertical-align:top}
th{width:13rem;color:var(--mut);font-weight:600;white-space:nowrap}
code,.addr,.sel,.val{font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-size:.86em}
.cd{display:block;overflow-wrap:anywhere;background:var(--code);padding:.5rem;border-radius:4px}
.addr{color:var(--acc);text-decoration:none}.addr:hover{text-decoration:underline}
.lbl{color:var(--mut)}.warn{color:var(--warnc);font-weight:600}
.box{border-left:3px solid var(--acc);background:var(--code);padding:.6rem .9rem;margin:1rem 0;border-radius:0 4px 4px 0}
details{border:1px solid var(--line);border-radius:6px;padding:.5rem .75rem;margin:.75rem 0}
summary{cursor:pointer;font-weight:600}
.cpb{font:11px/1 ui-monospace,monospace;padding:.15rem .4rem;margin-right:.35rem;border:1px solid var(--line);border-radius:4px;background:var(--code);color:var(--fg);cursor:pointer}.cpb:hover{border-color:var(--acc)}
.meta{color:var(--mut);font-size:.9em}
pre{white-space:pre-wrap;overflow-wrap:anywhere;background:var(--code);padding:.75rem;border-radius:4px}
</style>
<h1>${esc(title)}</h1>
<p class="meta">Generated from <code>calldata.json</code> &mdash; the same bytes the Forge builder emits, decoded rather than re-encoded.</p>

<div class="box">Thirteen entries. Entries 0&ndash;3 are <strong>direct Ethereum</strong> Timelock calls: (0) remove one
nominee from VoteWeighting; (1) set the maximum staking incentive per nominee per epoch to 2000 OLAS, effective from the
epoch after execution; (2) update the staking verifier limits; (3) remove one staking contract from the staking factory.
Entries 4&ndash;9 are <strong>bridged</strong> to the governance mediators on Gnosis, Polygon, Optimism, Base, Celo and
Mode: each updates that chain's verifier limits and removes the listed staking contracts. Entries 10&ndash;12 are
<strong>retryable tickets</strong> to Arbitrum and Robinhood. In total 156 staking contracts are removed; removal is
permanent. Total ETH value is <strong>0.000345 ETH</strong>, for the three tickets.</div>

<table>
<tr><th>proposalId</th><td><code>${proposalId}</code></td></tr>
<tr><th>proposalId (uint)</th><td><code>${ethers.BigNumber.from(proposalId).toString()}</code></td></tr>
<tr><th>descriptionHash</th><td><code>${descriptionHash}</code></td></tr>
<tr><th>entries</th><td><span class="val">${entries.length}</span> &mdash; 4 direct L1 + 6 bridged messages + 3 retryable tickets</td></tr>
<tr><th>total value</th><td><span class="val">${totalValue.toString()}</span> wei</td></tr>
</table>

${body}

<details open><summary><strong>Safe Transaction Builder</strong> &mdash; copy straight in (no whitespace)</summary>
<p class="meta">New transaction &rarr; enter custom data. propose() carries <strong>value 0</strong>. The ${totalValue.toString()} wei for the tickets is needed at execution: send it with execute(), or fund the Timelock first.</p>
<table>
<tr><th>to (GovernorOLAS)</th><td>${cp(GOVERNOR)}</td></tr>
<tr><th>value (wei)</th><td>${cp("0")}</td></tr>
<tr><th>data (propose calldata)</th><td>${cp(proposeData, true)}</td></tr>
</table>
<p class="meta">Or, with the ABI method <code>propose(address[],uint256[],bytes[],string)</code>, these compact inputs:</p>
<table>
<tr><th>targets</th><td>${cp(JSON.stringify(targets))}</td></tr>
<tr><th>values</th><td>${cp(JSON.stringify(values))}</td></tr>
<tr><th>calldatas</th><td>${cp(JSON.stringify(calldatas), true)}</td></tr>
<tr><th>description</th><td>${cp(description, true)}</td></tr>
</table>
</details>
`;

html += `<script>
document.querySelectorAll(".cpb").forEach(function (b) {
  b.addEventListener("click", function () {
    var el = document.getElementById(b.dataset.t);
    navigator.clipboard.writeText(el.textContent).then(function () {
      var o = b.textContent; b.textContent = "copied"; setTimeout(function () { b.textContent = o; }, 1200);
    });
  });
});
</script>
`;

const outPath = path.join(dir, path.basename(dir) + ".html");
fs.writeFileSync(outPath, html);
console.log("wrote", outPath);
console.log("proposalId    ", proposalId);
console.log("descriptionHash", descriptionHash);
