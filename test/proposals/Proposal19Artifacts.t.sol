// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {Proposal19} from "../../scripts/proposals/proposal_19/Proposal19.s.sol";

/// @dev Asserts the committed artifacts AGREE WITH THE BUILDER, rather than merely being decodable:
///      every calldata.json entry (target, value, calldata) equals Proposal19.buildProposal(),
///      description.txt equals the builder's description byte-for-byte, and the proposalId /
///      descriptionHash recomputed from the committed artifacts equal the committed constants below.
///      This is the automated drift check the proposal checklist requires; it needs no RPC.
/// Run: cd <repo> && forge test --match-contract Proposal19Artifacts -vv
contract Proposal19Artifacts is Test {
    // Committed values — must match README.md / proposal_19.html / the submitted proposal.
    bytes32 constant EXPECTED_PROPOSAL_ID = 0x006f17141b26704ccdddd3440dfbbe160a9d6f20330c113932676be4d2114647;
    bytes32 constant EXPECTED_DESC_HASH   = 0x41bfb0406e08bf379f0bc1776757b3ec144c1e87035546e6e1db0deba5c75907;
    // 8 retryable tickets (Arbitrum + Robinhood), each maxSubmissionCost(90e12) + gasLimit(3e5)*maxFeePerGas(5e7).
    uint256 constant EXPECTED_TOTAL_VALUE = 840000000000000;

    string constant DIR = "scripts/proposals/proposal_19/";

    function test_artifacts_match_builder() public {
        Proposal19 p = new Proposal19();
        (address[] memory t, uint256[] memory v, bytes[] memory c, string memory desc) = p.buildProposal();

        // 1) description.txt == builder description (byte-for-byte), and its hash == committed.
        string memory fileDesc = vm.readFile(string.concat(DIR, "description.txt"));
        assertEq(keccak256(bytes(fileDesc)), keccak256(bytes(desc)), "description.txt != builder description");
        bytes32 descHash = keccak256(bytes(desc));
        assertEq(descHash, EXPECTED_DESC_HASH, "descriptionHash != committed");

        // 2) each calldata.json entry == builder entry, AND the arrays are the same length (so an
        //    appended entry in calldata.json cannot slip past the 0..9 loop).
        string memory json = vm.readFile(string.concat(DIR, "calldata.json"));
        assertEq(t.length, 15, "unexpected builder entry count");
        assertEq(_count(json, "\"target\""), t.length, "calldata.json entry count != builder");
        uint256 total;
        for (uint256 i; i < t.length; ++i) {
            string memory base = string.concat("$[", vm.toString(i), "]");
            assertEq(vm.parseJsonAddress(json, string.concat(base, ".target")), t[i], "target mismatch");
            assertEq(vm.parseJsonBytes(json, string.concat(base, ".calldata")), c[i], "calldata mismatch");
            assertEq(vm.parseJsonString(json, string.concat(base, ".value")), vm.toString(v[i]), "value mismatch");
            total += v[i];
        }
        assertEq(total, EXPECTED_TOTAL_VALUE, "total ETH value != committed");

        // 3) proposalId recomputed from the (builder == committed) arrays equals the committed id.
        bytes32 pid = keccak256(abi.encode(t, v, c, descHash));
        assertEq(pid, EXPECTED_PROPOSAL_ID, "proposalId != committed");
    }

    // Count non-overlapping occurrences of `needle` in `hay`.
    function _count(string memory hay, string memory needle) internal pure returns (uint256 n) {
        bytes memory h = bytes(hay);
        bytes memory nd = bytes(needle);
        if (nd.length == 0 || h.length < nd.length) return 0;
        for (uint256 i; i + nd.length <= h.length; ++i) {
            bool match_ = true;
            for (uint256 j; j < nd.length; ++j) {
                if (h[i + j] != nd[j]) { match_ = false; break; }
            }
            if (match_) { ++n; i += nd.length - 1; }
        }
    }
}
