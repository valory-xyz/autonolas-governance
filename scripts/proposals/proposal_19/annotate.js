/*global process, __dirname*/
// Generates a self-contained, collapsible HTML breakdown of proposal 19 (L2 dispenser migration).
// DECODES the authoritative calldata produced by the Forge builder (calldata.json), so the artifact
// cannot drift from what is voted.
//
// Usage (from repo root):
//   node scripts/proposals/proposal_19/annotate.js "Proposal 19 — L2 staking dispenser migration"
// Writes proposal_19.html next to this script.

const fs = require("fs");
const path = require("path");
const { ethers } = require("ethers");

const abi = ethers.utils.defaultAbiCoder;
const lc = (a) => (a || "").toLowerCase();

const ADDR = {
    // L1 bridge entrypoints
    "0xfe5e5d361b2ad62c541bab87c45a0b9b018389a2": { label: "Polygon FxRoot (L1)", chain: 1 },
    "0x4c36d2919e407f0cc2ee3c993ccf8ac26d9ce64e": { label: "Gnosis AMB (L1)", chain: 1 },
    "0x25ace71c97b33cc4729cf772ae268934f7ab5fa1": { label: "Optimism L1CrossDomainMessenger", chain: 1 },
    "0x866e82a600a1414e583f7f13623f1ac5d58b0afa": { label: "Base L1CrossDomainMessenger", chain: 1 },
    "0x1ac1181fc4e4f877963680587aeaa2c90d7ebb95": { label: "Celo L1CrossDomainMessenger", chain: 1 },
    "0x95bdca6c8edeb69c98bd5bd17660bacef1298a6f": { label: "Mode L1CrossDomainMessenger", chain: 1 },
    "0x4dbd4fc535ac27206064b68ffcf827b0a60bab3f": { label: "Arbitrum Inbox (L1)", chain: 1 },
    "0x1a07cc4bd17e0118bdb54d70990d2158abad7a2d": { label: "Robinhood Inbox (L1)", chain: 1 },
    "0xc40c79c275f3fa1f3f4c723755c81ed2d53a8d81": { label: "OLD RobinhoodTargetDispenserL2", chain: 4663 },
    "0xb4096d181c08ddf75f1a63918cca0d1023c4e6c7": { label: "LEGACY CeloTargetDispenserL2 (wrapped OLAS)", chain: 42220 },
    "0xacffae8e57ec6e394eb1b41939a8cf7892dbdc51": { label: "Wormhole-wrapped OLAS (Celo)", chain: 42220 },
    "0x796dff6d74f3e27060b71255fe517bfb23c93eed": { label: "Wormhole Token Bridge (Celo)", chain: 42220 },
    "0x51eb65012ca5ceb07320c497f4151ac207fea4e0": { label: "OLAS Burner (Ethereum)", chain: 1 },
    // L2 mediators (own both old and new dispenser)
    "0x9338b5153ae39bb89f50468e608ed9d764b755fd": { label: "FxGovernorTunnel (Polygon) / OptimismMessenger (Mode)" },
    "0x15bd56669f57192a97df41a2aa8f4403e9491776": { label: "HomeMediator (Gnosis L2)", chain: 100 },
    "0x87c511c8ae3faf0063b3f3cf9c6ab96c4aa5c60c": { label: "OptimismMessenger (Optimism L2)", chain: 10 },
    "0xe49cb081e8d96920c38aa7ab90cb0294ab4bc8ea": { label: "OptimismMessenger (Base L2)", chain: 8453 },
    "0xc14e191a64a7fb0e5790a8a0b9a58683dffce04d": { label: "OptimismMessenger (Celo L2)", chain: 42220 },
    "0x4d30f68f5aa342d296d4dee4bb1cacca912da70f": { label: "Aliased Timelock (Arbitrum L2 owner)", chain: 42161 },
    // OLD L2 dispensers (sources)
    "0x17d96ba4532fe91809326092fe4d5606a7b7a0d8": { label: "OLD PolygonTargetDispenserL2", chain: 137 },
    "0x5b6c538c7b2e0b44fa8a3b7a0532ef797b07d0e9": { label: "OLD GnosisTargetDispenserL2", chain: 100 },
    "0xaea9ef993d8a1a164397642648df43f053d43d85": { label: "OLD OptimismTargetDispenserL2", chain: 10 },
    "0x9ec97be9ff55ff11606ce7c589956f7bf3d0b241": { label: "OLD BaseTargetDispenserL2", chain: 8453 },
    "0x4891f5894634dcd6d11644fe8e56756ef2681582": { label: "OLD CeloTargetDispenserL2", chain: 42220 },
    "0xeb5638eefe289691ece01943f768edbf96258a80": { label: "OLD ModeTargetDispenserL2", chain: 34443 },
    "0x5953f21495bd9af1d78e87bb42accaa55c1e896c": { label: "OLD ArbitrumTargetDispenserL2", chain: 42161 },
    // NEW L2 dispensers (destinations)
    "0x3284f2da76f4f7ac749fd072c366af688d76a8ad": { label: "NEW PolygonTargetDispenserL2", chain: 137 },
    "0x0f991957e0eb075e55c31635df297d5c0a0774e2": { label: "NEW GnosisTargetDispenserL2", chain: 100 },
    "0x5050c577583d25ff9c9492a39e8d1b94028ffa55": { label: "NEW OptimismTargetDispenserL2", chain: 10 },
    "0x6d8cbebcad7397c63347d44448147db05e7d17b0": { label: "NEW BaseTargetDispenserL2", chain: 8453 },
    "0x6f121552765424f0b2331b541c0938480ca314db": { label: "NEW CeloTargetDispenserL2", chain: 42220 },
    "0x90b8e448ca219c01e1516d11aa49442674855c94": { label: "NEW Mode/Robinhood TargetDispenserL2" },
    "0x820ca542d5876fdef240584f6f3924852d527fed": { label: "NEW ArbitrumTargetDispenserL2", chain: 42161 },
};
const OUTER = {
    "0xb4720477": "sendMessageToChild(address,bytes)",
    "0xdc8601b3": "requireToPassMessage(address,bytes,uint256)",
    "0x3dbb202b": "sendMessage(address,bytes,uint32)",
    "0x679b6ded": "createRetryableTicket(address,uint256,uint256,address,address,uint256,uint256,bytes)",
};
const INNER = {
    "0x8456cb59": "pause()",
    "0xce5494bb": "migrate(address)",
    "0x32cbdd21": "updateWithheldAmountMaintenance(uint256)",
    "0x7424ddc8": "syncWithheldAmount(bytes)",
    "0xf77bc059": "requestWithheldAmountSync(bytes)",
    "0x095ea7b3": "approve(address,uint256)",
    "0x0f5287b0": "transferTokens(address,uint256,uint16,bytes32,uint256,uint32)",
};
const EXPLORER = {
    1: "https://etherscan.io/address/", 100: "https://gnosisscan.io/address/", 137: "https://polygonscan.com/address/",
    10: "https://optimistic.etherscan.io/address/", 8453: "https://basescan.org/address/",
    42161: "https://arbiscan.io/address/", 42220: "https://celoscan.io/address/", 34443: "https://explorer.mode.network/address/",
    4663: "https://robinhoodchain.blockscout.com/address/",
};
const esc = (s) => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
const addrSpan = (a, chain) => {
    const e = ADDR[lc(a)];
    const c = e && e.chain ? e.chain : (chain || 1);
    const url = (EXPLORER[c] || EXPLORER[1]) + a;
    const lbl = e ? ` <span class="lbl">// ${esc(e.label)}</span>` : " <span class=\"warn\">// UNLABELLED — verify before voting</span>";
    return `<a class="addr" href="${url}" target="_blank" rel="noopener">${esc(a)}</a>${lbl}`;
};

// Unpack the mediators' shared buffer: target(20) | value(uint96,12) | len(uint32,4) | data , repeated.
function unpackBuffer(hex, chain) {
    let p = hex.replace(/^0x/, "");
    const rows = [];
    let idx = 0;
    while (p.length >= 72) {
        const tgt = "0x" + p.slice(0, 40);
        const len = parseInt(p.slice(64, 72), 16);
        const data = "0x" + p.slice(72, 72 + len * 2);
        rows.push(innerCallRow(idx, tgt, data, chain));
        p = p.slice(72 + len * 2);
        idx++;
    }
    return rows.join("");
}
function innerCallRow(idx, target, data, chain) {
    const sel = data.slice(0, 10);
    const sig = INNER[sel] || "UNKNOWN";
    let extra = "";
    if (sel === "0xce5494bb") {
        const [n] = abi.decode(["address"], "0x" + data.slice(10));
        extra = `<br>&nbsp;&nbsp;&rarr; new dispenser ${addrSpan(n, chain)}`;
    } else if (sel === "0x32cbdd21") {
        const [amt] = abi.decode(["uint256"], "0x" + data.slice(10));
        extra = `<br>&nbsp;&nbsp;withheldAmount = <span class="val">${amt.toString()}</span> <span class="lbl">// ${ethers.utils.formatEther(amt)} OLAS</span>`;
    } else if (sel === "0x095ea7b3") {
        const [sp, amt] = abi.decode(["address", "uint256"], "0x" + data.slice(10));
        extra = `<br>&nbsp;&nbsp;spender ${addrSpan(sp, chain)}<br>&nbsp;&nbsp;amount <span class="val">${amt.toString()}</span> <span class="lbl">// ${ethers.utils.formatEther(amt)} wrapped OLAS</span>`;
    } else if (sel === "0x0f5287b0") {
        const [tok, amt, rc, recip] = abi.decode(["address", "uint256", "uint16", "bytes32"], "0x" + data.slice(10));
        const recipAddr = "0x" + recip.slice(26);
        extra = `<br>&nbsp;&nbsp;token ${addrSpan(tok, chain)}<br>&nbsp;&nbsp;amount <span class="val">${amt.toString()}</span> <span class="lbl">// ${ethers.utils.formatEther(amt)} OLAS</span>` +
            `<br>&nbsp;&nbsp;recipientChain <span class="val">${rc}</span> <span class="lbl">// ${rc === 2 ? "Ethereum" : "?"}</span><br>&nbsp;&nbsp;recipient ${addrSpan(recipAddr, 1)}`;
    }
    return `<tr><th>call[${idx}]</th><td>${addrSpan(target, chain)}<br>&nbsp;&nbsp;<span class="sel">${esc(sel)}</span> <span class="lbl">// ${esc(sig)}</span>${extra}</td></tr>`;
}

function decodeEntry(e) {
    const sel = e.calldata.slice(0, 10);
    const sig = OUTER[sel];
    if (!sig) return `<tr><td><span class="warn">UNKNOWN SELECTOR ${esc(sel)}</span></td></tr>`;
    const types = sig.slice(sig.indexOf("(") + 1, -1).split(",");
    const d = abi.decode(types, "0x" + e.calldata.slice(10));
    let rows = "";
    if (sel === "0xb4720477") { // Polygon: buffer is d[1]
        rows += `<tr><th>bridge</th><td>Polygon FxRoot &rarr; ${addrSpan(d[0], 137)}</td></tr>`;
        rows += unpackBuffer(d[1], 137);
    } else if (sel === "0xdc8601b3") { // Gnosis AMB: d[1] = processMessageFromForeign(buffer)
        const [buf] = abi.decode(["bytes"], "0x" + d[1].slice(10));
        rows += `<tr><th>bridge</th><td>Gnosis AMB &rarr; ${addrSpan(d[0], 100)} (gas ${d[2].toString()})</td></tr>`;
        rows += unpackBuffer(buf, 100);
    } else if (sel === "0x3dbb202b") { // OP-stack: d[1] = processMessageFromSource(buffer)
        const [buf] = abi.decode(["bytes"], "0x" + d[1].slice(10));
        const ch = ADDR[lc(d[0])] ? ADDR[lc(d[0])].chain : 0;
        rows += `<tr><th>bridge</th><td>OP-stack sendMessage &rarr; ${addrSpan(d[0], ch)} (minGas ${d[2].toString()})</td></tr>`;
        rows += unpackBuffer(buf, ch);
    } else if (sel === "0x679b6ded") { // Arbitrum retryable: single call to d[0] with data d[7]
        const ch = 42161;
        rows += `<tr><th>ticket to</th><td>${addrSpan(d[0], ch)}</td></tr>`;
        rows += `<tr><th>maxSubmissionCost</th><td><span class="val">${d[2].toString()}</span></td></tr>`;
        rows += `<tr><th>gasLimit / maxFee</th><td><span class="val">${d[5].toString()}</span> / <span class="val">${d[6].toString()}</span></td></tr>`;
        rows += `<tr><th>refunds</th><td>${addrSpan(d[3], ch)}</td></tr>`;
        rows += innerCallRow(0, d[0], d[7], ch);
    }
    return rows;
}

const title = process.argv[2] || "Proposal 19 — L2 staking dispenser migration";
const dir = __dirname;
const entries = JSON.parse(fs.readFileSync(path.join(dir, "calldata.json"), "utf8"));
const description = fs.readFileSync(path.join(dir, "description.txt"), "utf8");
const targets = entries.map((e) => e.target);
const values = entries.map((e) => e.value);
const calldatas = entries.map((e) => e.calldata);
const descriptionHash = ethers.utils.keccak256(ethers.utils.toUtf8Bytes(description));
const proposalId = ethers.utils.keccak256(abi.encode(["address[]", "uint256[]", "bytes[]", "bytes32"], [targets, values, calldatas, descriptionHash]));
let totalValue = ethers.BigNumber.from(0);
values.forEach((v) => (totalValue = totalValue.add(v)));

// Full propose() calldata for the Safe Transaction Builder (custom-data mode). propose() itself
// carries no ETH; the entries' ETH (the Arbitrum tickets) is spent by the executor at execution.
const GOVERNOR = "0x060D0CBdDFb0498d610E2EF55C01516B5B1251E6";
const proposeData = new ethers.utils.Interface([
    "function propose(address[] targets,uint256[] values,bytes[] calldatas,string description)",
]).encodeFunctionData("propose", [targets, values, calldatas, description]);

// Copy-exact field: the <code> holds only the value (no surrounding whitespace); the button copies
// its textContent verbatim, so a Safe Transaction Builder paste carries no whitespace.
let _cid = 0;
const cp = (v, big) => {
    const id = "cp" + _cid++;
    return `<button class="cpb" data-t="${id}">copy</button> <code id="${id}"${big ? " class=\"cd\"" : ""}>${esc(v)}</code>`;
};

const body = entries.map((e) => {
    const outer = OUTER[e.calldata.slice(0, 10)] || e.calldata.slice(0, 10);
    return `<details open><summary>entry ${e.index} &mdash; <code>${esc(outer)}</code></summary>
<table>
<tr><th>target</th><td>${addrSpan(e.target, 1)}</td></tr>
<tr><th>value</th><td><span class="val">${esc(e.value)}</span> wei</td></tr>
${decodeEntry(e)}
<tr><th>calldata</th><td><code class="cd">${esc(e.calldata)}</code></td></tr>
</table></details>`;
}).join("\n");

let html = `<!doctype html><meta charset="utf-8"><title>${esc(title)}</title>
<style>
:root{--bg:#fff;--fg:#1a1a1a;--mut:#666;--acc:#0b5;--warnc:#b00;--line:#e3e3e3;--code:#f6f6f6}
@media(prefers-color-scheme:dark){:root{--bg:#121212;--fg:#e8e8e8;--mut:#9a9a9a;--acc:#4c9;--warnc:#f77;--line:#333;--code:#1c1c1c}}
body{background:var(--bg);color:var(--fg);font:14px/1.55 system-ui,-apple-system,"Segoe UI",sans-serif;margin:0 auto;padding:2rem 1.25rem;max-width:62rem}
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

<div class="box">For each of <strong>eight chains</strong> this proposal, through that chain's bridge, runs a batch on the
staking target dispensers it owns: <strong>pause</strong> the old dispenser, <strong>migrate</strong> its OLAS balance
to the new dispenser, set the new dispenser's <strong>withheld amount</strong> to that balance, and <strong>sync</strong>
it back to the Ethereum Dispenser. Entries 0&ndash;5 are one bridged message per mediator chain (Polygon, Gnosis,
Optimism, Base, Celo, Mode); entries 6&ndash;13 are four ordered retryable tickets each for Arbitrum and Robinhood
(the eight ETH-carrying entries). Entry 14 is a separate <strong>legacy Celo</strong> recovery: it pauses a superseded
dispenser holding Wormhole-wrapped OLAS, migrates it to the Celo mediator, and bridges it back to Ethereum through
the Wormhole token bridge to the OLAS Burner, reducing circulating supply.</div>

<table>
<tr><th>proposalId</th><td><code>${proposalId}</code></td></tr>
<tr><th>descriptionHash</th><td><code>${descriptionHash}</code></td></tr>
<tr><th>entries</th><td><span class="val">${entries.length}</span> &mdash; 6 mediator batches + 8 retryable tickets (Arbitrum+Robinhood) + 1 legacy-Celo leg</td></tr>
<tr><th>total value</th><td><span class="val">${totalValue.toString()}</span> wei</td></tr>
</table>

${body}

<details open><summary><strong>Safe Transaction Builder</strong> &mdash; copy straight in (no whitespace)</summary>
<p class="meta">New transaction &rarr; enter custom data. propose() carries <strong>value 0</strong>; the entries' ETH (the eight Arbitrum+Robinhood tickets, ${totalValue.toString()} wei total) is paid by the executor at execution, not here.</p>
<table>
<tr><th>to (GovernorOLAS)</th><td>${cp(GOVERNOR)}</td></tr>
<tr><th>value (wei)</th><td>${cp("0")}</td></tr>
<tr><th>data (propose calldata)</th><td>${cp(proposeData, true)}</td></tr>
</table>
<p class="meta">Or, with the ABI method <code>propose(address[],uint256[],bytes[],string)</code>, these compact inputs:</p>
<table>
<tr><th>targets</th><td>${cp(JSON.stringify(targets), true)}</td></tr>
<tr><th>values</th><td>${cp(JSON.stringify(values))}</td></tr>
<tr><th>calldatas</th><td>${cp(JSON.stringify(calldatas), true)}</td></tr>
<tr><th>description</th><td>${cp(description, true)}</td></tr>
</table>
</details>

<details><summary>description (must match the builder constant byte-for-byte)</summary>
<pre>${esc(description)}</pre></details>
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

fs.writeFileSync(path.join(dir, path.basename(dir) + ".html"), html);
console.log("wrote", path.join(dir, path.basename(dir) + ".html"));
console.log("proposalId    ", proposalId);
console.log("descriptionHash", descriptionHash);
