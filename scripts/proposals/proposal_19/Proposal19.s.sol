// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script, console2} from "forge-std/Script.sol";

// ============================================================================================
// PROPOSAL 19 — migrate each L2 staking target dispenser to its newly deployed successor and
// carry the withheld OLAS balance across, then report it back to the L1 Dispenser.
//
// Ten actions across seven chains. For every chain the batch, executed by that chain's bridge
// mediator (which owns both the old and the new dispenser), is:
//   1) pause()                                  on the OLD dispenser (migrate requires paused)
//   2) migrate(NEW)                             on the OLD dispenser (sweeps its full OLAS
//                                               balance to NEW, zeroes the old owner, one-way)
//   3) updateWithheldAmountMaintenance(balance) on the NEW dispenser (NEW deploys at 0; set its
//                                               withheldAmount to the migrated balance)
//   4) syncWithheldAmount(payload)              on the NEW dispenser (report the withheld amount
//                                               up to the L1 Dispenser; GNOSIS uses the
//                                               request/relay split — see below)
//
// The `balance` passed to updateWithheldAmountMaintenance is a PARAMETER of this proposal (the
// setter stores it without reading the token balance). It must equal the OLD dispenser's actual
// OLAS balance at execution; re-verify each against a live read before executing.
//
// SIX MEDIATOR CHAINS carry the four calls as ONE packed buffer the mediator unpacks and runs in
// order, atomically:  target(20) | value(uint96,12) | payloadLength(uint32,4) | payload , repeated.
//   - Polygon: FxRoot.sendMessageToChild carries the packed buffer DIRECTLY (FxChild calls
//     processMessageFromRoot itself).
//   - Gnosis and OP-stack: the bridge calls the mediator, so the message is the ENCODED CALL
//     processMessageFromForeign(bytes) / processMessageFromSource(bytes) wrapping the buffer.
//
// GNOSIS uses the request/relay split: its new dispenser's syncWithheldAmount reverts inside an
// AMB delivery, so step 4 arms requestWithheldAmountSync (owner-only, sends nothing). The
// permissionless relayWithheldAmountSync is run separately once the AMB is idle. The relay reads
// withheldAmount at RELAY time, so step 3 (which sets it) ships in the same batch, before step 4.
//
// ARBITRUM has no L2 governance receiver: the dispensers' owner is the L1 Timelock's L2 ALIAS,
// so a retryable ticket arrives already authorised and calls a dispenser directly, ONE call per
// ticket. The four calls are therefore four ordered retryable tickets ([6]..[9]), each carrying
// maxSubmissionCost + gasLimit*maxFeePerGas as `value`, refunds to the ALIAS. migrate reverts
// unless pause has landed and sync reports only what updateWithheldAmountMaintenance set, so the
// operator redeems the tickets in order (pause -> migrate -> restore -> sync). Only migrate is
// hard-guarded (it reverts unless pause landed); restore/sync are NOT guarded against running
// early, so safe ordering is operational, not something out-of-order auto-redeem always reverts.
// A failed auto-redeem is manually redeemable within the 7-day window; a ticket that expires
// unredeemed leaves that OLAS safely on the old Arbitrum dispenser.
//
// proposalId = keccak256(abi.encode(targets, values, calldatas, keccak256(bytes(description)))).
// description.txt MUST match the DESCRIPTION string below byte-for-byte before submission.
// ============================================================================================
abstract contract Proposal19Builder {
    // ---- L1 bridge entrypoints ----
    address internal constant TIMELOCK = 0x3C1fF68f5aa342D296d4DEe4Bb1cACCA912D95fE;
    address internal constant FX_ROOT = 0xfe5e5D361b2ad62c541bAb87C45a0B9B018389a2;
    address internal constant AMB_FOREIGN = 0x4C36d2919e407f0Cc2Ee3c993ccF8ac26d9CE64e;
    address internal constant OPTIMISM_L1CDM = 0x25ace71c97B33Cc4729CF772ae268934F7ab5fA1;
    address internal constant BASE_L1CDM = 0x866E82a600A1414e583f7F13623F1aC5d58b0Afa;
    address internal constant CELO_L1CDM = 0x1AC1181fc4e4F877963680587AEAa2C90D7EbB95;
    address internal constant MODE_L1CDM = 0x95bDCA6c8EdEB69C98Bd5bd17660BaCef1298A6f;
    address internal constant ARBITRUM_INBOX = 0x4Dbd4fc535Ac27206064B68FfCf827b0A60BAB3f;

    // ---- L2 governance receivers (own BOTH the old and the new dispenser on each chain) ----
    // Polygon FxGovernorTunnel. Shares its numeric address with Mode's mediator (aligned nonces).
    address internal constant FX_TUNNEL_L2 = 0x9338b5153AE39BB89f50468E608eD9d764B755fD;
    address internal constant GNOSIS_MEDIATOR_L2 = 0x15bd56669F57192a97dF41A2aa8f4403e9491776;
    address internal constant OPTIMISM_MESSENGER_L2 = 0x87c511c8aE3fAF0063b3F3CF9C6ab96c4AA5C60c;
    address internal constant BASE_MESSENGER_L2 = 0xE49CB081e8d96920C38aA7AB90cb0294ab4Bc8EA;
    address internal constant CELO_MESSENGER_L2 = 0xC14E191A64a7FB0e5790a8a0B9a58683dFFce04d;
    // Mode mediator. Shares its numeric address with Polygon's FxGovernorTunnel (aligned nonces).
    address internal constant MODE_MESSENGER_L2 = 0x9338b5153AE39BB89f50468E608eD9d764B755fD;
    address internal constant TIMELOCK_ARBITRUM_ALIAS = 0x4d30F68F5AA342d296d4deE4bB1Cacca912dA70F;

    // ---- OLD L2 staking target dispensers (migration sources) ----
    address internal constant POLYGON_OLD = 0x17d96ba4532fe91809326092fE4D5606A7B7a0d8;
    address internal constant GNOSIS_OLD = 0x5b6c538C7b2E0b44Fa8A3B7a0532EF797b07d0E9;
    address internal constant OPTIMISM_OLD = 0xaea9ef993d8a1A164397642648DF43F053d43D85;
    address internal constant BASE_OLD = 0x9Ec97Be9FF55ff11606ce7c589956f7Bf3D0b241;
    address internal constant CELO_OLD = 0x4891f5894634DcD6d11644fe8E56756EF2681582;
    address internal constant MODE_OLD = 0xEB5638eefE289691EcE01943f768EDBF96258a80;
    address internal constant ARBITRUM_OLD = 0x5953f21495BD9aF1D78e87bb42AcCAA55C1e896C;

    // ---- NEW L2 staking target dispensers (migration destinations) ----
    address internal constant POLYGON_NEW = 0x3284f2Da76f4f7ac749Fd072c366Af688d76a8AD;
    address internal constant GNOSIS_NEW = 0x0F991957e0Eb075E55c31635df297D5c0a0774e2;
    address internal constant OPTIMISM_NEW = 0x5050c577583D25Ff9C9492A39e8D1B94028ffA55;
    address internal constant BASE_NEW = 0x6D8CbEbCAD7397c63347D44448147Db05E7d17B0;
    address internal constant CELO_NEW = 0x6F121552765424f0B2331B541C0938480cA314Db;
    address internal constant MODE_NEW = 0x90b8E448cA219C01e1516D11Aa49442674855c94;
    address internal constant ARBITRUM_NEW = 0x820ca542d5876FDEf240584F6f3924852D527FED;

    // ---- per-chain migrated OLAS balance (Phase-0 reads, 2026-11-29). Re-verify before execute. ----
    uint256 internal constant POLYGON_BAL = 98400911699168997826922;
    uint256 internal constant GNOSIS_BAL = 2666270908590375917380003;
    uint256 internal constant OPTIMISM_BAL = 224731637798099354993321;
    uint256 internal constant BASE_BAL = 1379805786264393888298865;
    uint256 internal constant CELO_BAL = 724803184080679919015;
    uint256 internal constant MODE_BAL = 703245027245709627511492;
    uint256 internal constant ARBITRUM_BAL = 724803184080679919015;

    // ---- Robinhood (chain 4663): an Arbitrum-Orbit chain, retryable via its own Inbox, dispensers
    //      owned by the same aliased Timelock as Arbitrum. Handled exactly like the Arbitrum leg. ----
    address internal constant ROBINHOOD_INBOX = 0x1A07cc4BD17E0118BdB54D70990D2158AbAD7a2D;
    address internal constant ROBINHOOD_OLD = 0xc40C79C275F3fA1F3f4c723755C81ED2D53A8D81;
    address internal constant ROBINHOOD_NEW = 0x90b8E448cA219C01e1516D11Aa49442674855c94; // shares its numeric address with MODE_NEW
    uint256 internal constant ROBINHOOD_BAL = 20820483592688112693339; // Phase-0 read 2026-11-30; re-verify

    // ---- Legacy Celo: a superseded dispenser holding Wormhole-wrapped OLAS. This proposal pauses it,
    //      migrates the wrapped OLAS to the Celo governance mediator, then has the mediator bridge it
    //      back to Ethereum (Wormhole) with the OLAS Burner as the recipient, so the released canonical
    //      OLAS is burned. Kept ACCOUNTING-SEPARATE from the current-token withheld sync above. ----
    address internal constant CELO_LEGACY_DISPENSER = 0xb4096d181C08DDF75f1A63918cCa0d1023C4e6C7;
    address internal constant CELO_WHOLAS = 0xaCFfAe8e57Ec6E394Eb1b41939A8CF7892DbDc51; // Wormhole-wrapped OLAS (Celo)
    address internal constant CELO_WORMHOLE_BRIDGE = 0x796Dff6D74F3E27060B71255Fe517BFb23C93eed; // Wormhole token bridge (Celo)
    address internal constant OLAS_BURNER_ETH = 0x51eb65012ca5cEB07320c497F4151aC207FEa4E0; // burns its OLAS balance on Ethereum
    uint16 internal constant WORMHOLE_CHAIN_ETH = 2; // Wormhole chain id for Ethereum
    uint256 internal constant CELO_LEGACY_BAL = 38627279583748003200000; // Phase-0 read 2026-11-30; re-verify

    // ---- bridge parameters ----
    uint32 internal constant OP_MIN_GAS = 2_000_000;
    uint256 internal constant AMB_GAS = 2_000_000;
    // Return (L2 -> L1) gas carried in the dispenser's own bridgePayload. Clamped to [300k, 2M] by
    // the dispenser; Polygon and Arbitrum ignore the payload entirely.
    uint256 internal constant RETURN_GAS = 300_000;

    // Arbitrum retryable pricing (see proposal 14 for the derivation). Priced as a ceiling; the
    // excess over the actual submission fee is refunded on L2. The operator redeems the four
    // tickets in order, so a short auto-redeem only means a ticket waits for manual redemption.
    uint256 internal constant ARB_MAX_SUBMISSION_COST = 90_000_000_000_000; // 2000 * 45 gwei ceiling
    uint256 internal constant ARB_GAS_LIMIT = 300_000;
    uint256 internal constant ARB_MAX_FEE_PER_GAS = 0.05 gwei;
    uint256 internal constant ARB_BASEFEE_CEILING = 45 gwei;

    string internal constant DESCRIPTION =
        "Olas L2 staking target dispenser migration on eight chains, plus a legacy wrapped-token recovery on Celo. For each of Polygon, Gnosis, Optimism, Base, Celo, Mode, Arbitrum and Robinhood, this proposal pauses the current staking target dispenser, migrates its OLAS balance to the newly deployed staking target dispenser on that chain, sets the withheld amount on the new dispenser equal to the migrated balance, and reports that withheld amount back to the Dispenser on Ethereum, so that future staking incentive transfers to each chain are netted against the balance it already holds. Separately on Celo, a superseded dispenser holding Wormhole-wrapped OLAS is paused, its wrapped-OLAS balance is migrated to the Celo governance mediator, and the mediator bridges that balance back to Ethereum through the Wormhole token bridge to the OLAS burner contract, reducing the circulating supply. The per-chain withheld amounts and the migrated wrapped-OLAS amount set by this proposal are parameters of the proposal. The Ethereum calls are bridged to each chain through its canonical bridge; the Arbitrum and Robinhood calls are sent as ordered retryable tickets, and this Ethereum transaction carries ETH to fund them. On Gnosis the synchronisation is armed as a request that is relayed to Ethereum in a separate permissionless step. In accordance with Autonolas DAO Constitution at ipfs://bafybeibrhz6hnxsxcbv7dkzerq4chssotexb276pidzwclbytzj7m4t47u";

    // ---- single-call encoders ----
    function cPause() public pure returns (bytes memory) {
        return abi.encodeWithSignature("pause()");
    }
    function cMigrate(address newDisp) public pure returns (bytes memory) {
        return abi.encodeWithSignature("migrate(address)", newDisp);
    }
    function cRestore(uint256 amount) public pure returns (bytes memory) {
        return abi.encodeWithSignature("updateWithheldAmountMaintenance(uint256)", amount);
    }
    function cSync(bytes memory bridgePayload) public pure returns (bytes memory) {
        return abi.encodeWithSignature("syncWithheldAmount(bytes)", bridgePayload);
    }
    function cRequestSync(bytes memory bridgePayload) public pure returns (bytes memory) {
        return abi.encodeWithSignature("requestWithheldAmountSync(bytes)", bridgePayload);
    }
    // ---- legacy-Celo bridge-back encoders ----
    function cApprove(address spender, uint256 amount) public pure returns (bytes memory) {
        return abi.encodeWithSignature("approve(address,uint256)", spender, amount);
    }
    function cTransferTokens(address token, uint256 amount, uint16 recipientChain, bytes32 recipient)
        public
        pure
        returns (bytes memory)
    {
        // Wormhole TokenBridge.transferTokens(token, amount, recipientChain, recipient, arbiterFee=0, nonce=0)
        return abi.encodeWithSignature(
            "transferTokens(address,uint256,uint16,bytes32,uint256,uint32)",
            token, amount, recipientChain, recipient, uint256(0), uint32(0)
        );
    }

    /// @dev Legacy-Celo recovery buffer, executed by the Celo mediator (which owns the legacy dispenser):
    ///      pause it, migrate its wrapped-OLAS balance to the mediator, approve the Wormhole token bridge,
    ///      and bridge the wrapped OLAS back to Ethereum with the OLAS Burner as the recipient (so the
    ///      released canonical OLAS is burned). The amount is a parameter; re-verify against the live
    ///      legacy balance before execution (Wormhole truncates sub-1e10-wei dust, left with the mediator).
    function legacyCeloBatch() public pure returns (bytes memory) {
        bytes32 burner = bytes32(uint256(uint160(OLAS_BURNER_ETH)));
        return bytes.concat(
            tup(CELO_LEGACY_DISPENSER, cPause()),
            tup(CELO_LEGACY_DISPENSER, cMigrate(CELO_MESSENGER_L2)),
            tup(CELO_WHOLAS, cApprove(CELO_WORMHOLE_BRIDGE, CELO_LEGACY_BAL)),
            tup(CELO_WORMHOLE_BRIDGE, cTransferTokens(CELO_WHOLAS, CELO_LEGACY_BAL, WORMHOLE_CHAIN_ETH, burner))
        );
    }

    /// @dev One entry in the mediators' shared packed buffer.
    function tup(address target, bytes memory data) public pure returns (bytes memory) {
        return abi.encodePacked(target, uint96(0), uint32(data.length), data);
    }

    /// @dev The four-call packed buffer for a mediator chain: pause+migrate on OLD, restore+sync on NEW.
    ///      `syncCall` is the pre-encoded step-4 call (syncWithheldAmount, or requestWithheldAmountSync
    ///      for Gnosis). Exposed so the leg tests replay the proposal's own bytes.
    function batch(address oldDisp, address newDisp, uint256 amount, bytes memory syncCall)
        public
        pure
        returns (bytes memory)
    {
        return bytes.concat(
            tup(oldDisp, cPause()),
            tup(oldDisp, cMigrate(newDisp)),
            tup(newDisp, cRestore(amount)),
            tup(newDisp, syncCall)
        );
    }

    function _opStack(address l1cdm, address messengerL2, bytes memory buffer) internal pure returns (address, bytes memory) {
        bytes memory l2call = abi.encodeWithSignature("processMessageFromSource(bytes)", buffer);
        return (l1cdm, abi.encodeWithSignature("sendMessage(address,bytes,uint32)", messengerL2, l2call, OP_MIN_GAS));
    }

    function _arbTicket(address to, bytes memory data) internal pure returns (bytes memory) {
        return abi.encodeWithSignature(
            "createRetryableTicket(address,uint256,uint256,address,address,uint256,uint256,bytes)",
            to,
            uint256(0),
            ARB_MAX_SUBMISSION_COST,
            TIMELOCK_ARBITRUM_ALIAS,
            TIMELOCK_ARBITRUM_ALIAS,
            ARB_GAS_LIMIT,
            ARB_MAX_FEE_PER_GAS,
            data
        );
    }

    function arbitrumTicketValue() public pure returns (uint256) {
        return ARB_MAX_SUBMISSION_COST + ARB_GAS_LIMIT * ARB_MAX_FEE_PER_GAS;
    }

    function buildProposal()
        public
        pure
        returns (address[] memory targets, uint256[] memory values, bytes[] memory calldatas, string memory description)
    {
        targets = new address[](15);
        values = new uint256[](15);
        calldatas = new bytes[](15);

        // [0] POLYGON — FxRoot carries the packed buffer directly. Payload for sync is empty (ignored).
        targets[0] = FX_ROOT;
        calldatas[0] = abi.encodeWithSignature(
            "sendMessageToChild(address,bytes)",
            FX_TUNNEL_L2,
            batch(POLYGON_OLD, POLYGON_NEW, POLYGON_BAL, cSync(""))
        );

        // [1] GNOSIS — AMB -> mediator; request/relay split (step 4 arms requestWithheldAmountSync).
        targets[1] = AMB_FOREIGN;
        calldatas[1] = abi.encodeWithSignature(
            "requireToPassMessage(address,bytes,uint256)",
            GNOSIS_MEDIATOR_L2,
            abi.encodeWithSignature(
                "processMessageFromForeign(bytes)",
                batch(GNOSIS_OLD, GNOSIS_NEW, GNOSIS_BAL, cRequestSync(abi.encode(RETURN_GAS)))
            ),
            AMB_GAS
        );

        // [2..5] OP-stack — same shape, four chains. Sync payload carries the return gas.
        (targets[2], calldatas[2]) =
            _opStack(OPTIMISM_L1CDM, OPTIMISM_MESSENGER_L2, batch(OPTIMISM_OLD, OPTIMISM_NEW, OPTIMISM_BAL, cSync(abi.encode(RETURN_GAS))));
        (targets[3], calldatas[3]) =
            _opStack(BASE_L1CDM, BASE_MESSENGER_L2, batch(BASE_OLD, BASE_NEW, BASE_BAL, cSync(abi.encode(RETURN_GAS))));
        (targets[4], calldatas[4]) =
            _opStack(CELO_L1CDM, CELO_MESSENGER_L2, batch(CELO_OLD, CELO_NEW, CELO_BAL, cSync(abi.encode(RETURN_GAS))));
        (targets[5], calldatas[5]) =
            _opStack(MODE_L1CDM, MODE_MESSENGER_L2, batch(MODE_OLD, MODE_NEW, MODE_BAL, cSync(abi.encode(RETURN_GAS))));

        // [6..9] ARBITRUM — four ordered retryable tickets, one call each; retryable legs carry value.
        uint256 tv = arbitrumTicketValue();
        targets[6] = ARBITRUM_INBOX; values[6] = tv; calldatas[6] = _arbTicket(ARBITRUM_OLD, cPause());
        targets[7] = ARBITRUM_INBOX; values[7] = tv; calldatas[7] = _arbTicket(ARBITRUM_OLD, cMigrate(ARBITRUM_NEW));
        targets[8] = ARBITRUM_INBOX; values[8] = tv; calldatas[8] = _arbTicket(ARBITRUM_NEW, cRestore(ARBITRUM_BAL));
        targets[9] = ARBITRUM_INBOX; values[9] = tv; calldatas[9] = _arbTicket(ARBITRUM_NEW, cSync(""));

        // [10..13] ROBINHOOD — identical Orbit/retryable shape, via the Robinhood Inbox.
        targets[10] = ROBINHOOD_INBOX; values[10] = tv; calldatas[10] = _arbTicket(ROBINHOOD_OLD, cPause());
        targets[11] = ROBINHOOD_INBOX; values[11] = tv; calldatas[11] = _arbTicket(ROBINHOOD_OLD, cMigrate(ROBINHOOD_NEW));
        targets[12] = ROBINHOOD_INBOX; values[12] = tv; calldatas[12] = _arbTicket(ROBINHOOD_NEW, cRestore(ROBINHOOD_BAL));
        targets[13] = ROBINHOOD_INBOX; values[13] = tv; calldatas[13] = _arbTicket(ROBINHOOD_NEW, cSync(""));

        // [14] LEGACY CELO — pause + migrate the wrapped OLAS to the Celo mediator, then bridge it back
        //      to Ethereum (Wormhole) to the OLAS Burner. Bridged via the same Celo OP-stack route as [4];
        //      this is a legacy-token recovery, kept separate from the current-token withheld sync.
        (targets[14], calldatas[14]) = _opStack(CELO_L1CDM, CELO_MESSENGER_L2, legacyCeloBatch());

        description = DESCRIPTION;
    }
}

/// @notice Run: forge script scripts/proposals/proposal_19/Proposal19.s.sol:Proposal19 --sig "run()"
contract Proposal19 is Script, Proposal19Builder {
    function run() external pure {
        (address[] memory targets, uint256[] memory values, bytes[] memory calldatas, string memory description) =
            buildProposal();
        uint256 totalValue;
        for (uint256 i; i < targets.length; ++i) {
            console2.log("--- entry", i);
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
