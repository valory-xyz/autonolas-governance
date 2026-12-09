/*global process, __dirname*/
// Generates a self-contained, collapsible HTML breakdown of proposal 20.
// It DECODES the authoritative calldata produced by the Forge builder (calldata.json), so the
// artifact cannot drift from what is voted.
//
// Usage (from repo root):
//   forge script scripts/proposals/proposal_20/Proposal20.s.sol:Proposal20 --sig "run()" > /tmp/run.txt
//   # (calldata.json already committed; regenerate it from the entry blocks if the builder changes)
//   node scripts/proposals/proposal_20/annotate.js "Proposal 20 — protocol maintenance"
// Writes proposal_20.html next to this script.

const fs = require("fs");
const path = require("path");
const { ethers } = require("ethers");

const abi = ethers.utils.defaultAbiCoder;
const lc = (a) => (a || "").toLowerCase();

const ADDR = {
    "0xc096362fa6f4a4b1a9ea68b1043416f3381ce300": { label: "Tokenomics (Ethereum)", chain: 1 },
    "0xa0da53447c0f6c4987964d8463da7e6628b30f82": { label: "Treasury (Ethereum)", chain: 1 },
    "0x78bd94f48cae623cc74828ecbfebe3bdf428d83d": { label: "Dispenser proxy (Ethereum)", chain: 1 },
    // L1 bridge entrypoints (called by the Timelock)
    "0x4c36d2919e407f0cc2ee3c993ccf8ac26d9ce64e": { label: "AMB foreign bridge → Gnosis (Ethereum)", chain: 1 },
    "0xfe5e5d361b2ad62c541bab87c45a0b9b018389a2": { label: "FxRoot → Polygon (Ethereum)", chain: 1 },
    "0x25ace71c97b33cc4729cf772ae268934f7ab5fa1": { label: "L1CrossDomainMessenger → Optimism (Ethereum)", chain: 1 },
    "0x866e82a600a1414e583f7f13623f1ac5d58b0afa": { label: "L1CrossDomainMessenger → Base (Ethereum)", chain: 1 },
    // L2 governance mediators (marketplace owners)
    "0x15bd56669f57192a97df41a2aa8f4403e9491776": { label: "HomeMediator (Gnosis)", chain: 100 },
    "0x9338b5153ae39bb89f50468e608ed9d764b755fd": { label: "FxGovernorTunnel (Polygon)", chain: 137 },
    "0x87c511c8ae3faf0063b3f3cf9c6ab96c4aa5c60c": { label: "OptimismMessenger (Optimism)", chain: 10 },
    "0xe49cb081e8d96920c38aa7ab90cb0294ab4bc8ea": { label: "OptimismMessenger (Base)", chain: 8453 },
    // L2 MechMarketplace proxies
    "0x735faab1c4ec41128c367afb5c3bac73509f70bb": { label: "MechMarketplace (Gnosis)", chain: 100 },
    "0x343f2b005cf6d70ba610cd9f1f1927049414b582": { label: "MechMarketplace (Polygon)", chain: 137 },
    "0x46c0d07f55d4f9b5eed2fc9680b5953e5fd7b461": { label: "MechMarketplace (Optimism)", chain: 10 },
    "0xf24ee42eda0fc9b33b7d41b06ee8ccd2ef7c5020": { label: "MechMarketplace (Base)", chain: 8453 },
    // Nevermined subscription mech factories (disabled by this proposal)
    "0x65fd74c29463afe08c879a3020323dd7df02da57": { label: "MechFactoryNvmSubscriptionNative (Gnosis)", chain: 100 },
    "0x43fb32f25dce34eb76c78c7a42c8f40f84bcd237": { label: "MechFactoryNvmSubscriptionTokenUSDC (Polygon)", chain: 137 },
    "0x02c26437b292d86c5f4f21bbcce0771948274f84": { label: "MechFactoryNvmSubscriptionTokenUSDC (Optimism)", chain: 10 },
    "0x847bbe8b474e0820215f818858e23f5f5591855a": { label: "MechFactoryNvmSubscriptionNative (Base)", chain: 8453 },
    "0x7bed01f8482ff686f025628e7780ca6c1f0559fc": { label: "MechFactoryNvmSubscriptionTokenUSDC (Base)", chain: 8453 },
    // Staking verifiers (owned by each chain's governance mediator) and the legacy StakingToken
    // implementations retired from their whitelists by this proposal
    "0x1d59dade4faea7771ec7221420012d413175404c": { label: "StakingVerifier (Gnosis)", chain: 100 },
    "0x10c5525f77f13b28f42c5626240c001c2d57cad4": { label: "StakingVerifier (Base)", chain: 8453 },
    "0x9ffc6b45568dfb1a6a0d9577c6985b4b7cd46701": { label: "StakingToken legacy implementation (Gnosis)", chain: 100 },
    "0x64003846b67d66afdfb03325fa4292b76fcf182f": { label: "StakingToken legacy implementation (Base)", chain: 8453 },
};

const SELSIG = {
    "0xd5297793": "changeManagers(address,address,address)",
    "0x63096509": "setPauseState(uint8)",
    "0xdc8601b3": "requireToPassMessage(address,bytes,uint256)",
    "0xb4720477": "sendMessageToChild(address,bytes)",
    "0x3dbb202b": "sendMessage(address,bytes,uint32)",
};
// inner selectors
const SEL_PMF  = "0xcd9e30d9"; // processMessageFromForeign(bytes)  (Gnosis HomeMediator)
const SEL_PMS  = "0xd3042d2b"; // processMessageFromSource(bytes)   (OptimismMessenger)
const SEL_SMFS = "0x087f08d4"; // setMechFactoryStatuses(address[],bool[])
const SEL_SIS  = "0x0bea55ed"; // setImplementationsStatuses(address[],bool[],bool)
// changeManagers has a different 1st parameter name on Tokenomics vs Treasury; the 3rd is the
// dispenser in both (zero args are skipped by the setter, leaving the other managers unchanged).
const MANAGER_ARGS = {
    "0xc096362fa6f4a4b1a9ea68b1043416f3381ce300": ["treasury", "depository", "dispenser"],
    "0xa0da53447c0f6c4987964d8463da7e6628b30f82": ["tokenomics", "depository", "dispenser"],
};
const PAUSE_STATE = { "0": "Unpaused", "1": "DevIncentivesPaused", "2": "StakingIncentivesPaused", "3": "AllPaused" };
const EXPLORER = {
    1: "https://etherscan.io/address/",
    100: "https://gnosisscan.io/address/",
    137: "https://polygonscan.com/address/",
    10: "https://optimistic.etherscan.io/address/",
    8453: "https://basescan.org/address/",
};
const CHAIN_NAME = { 1: "Ethereum", 100: "Gnosis", 137: "Polygon", 10: "Optimism", 8453: "Base" };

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
// Decode one inner call into rows: either setMechFactoryStatuses (marketplace) or
// setImplementationsStatuses (staking verifier).
function decodeInnerCall(c) {
    const sel = c.data.slice(0, 10);
    if (sel === SEL_SMFS) {
        const rows = [["marketplace", addrSpan(c.target)]];
        const [factories, statuses] = abi.decode(["address[]", "bool[]"], "0x" + c.data.slice(10));
        rows.push(["inner call", "<code>setMechFactoryStatuses(address[],bool[])</code>"]);
        for (let i = 0; i < factories.length; i++) {
            rows.push([`factory[${i}]`, `${addrSpan(factories[i])} <span class="lbl">// status → ${statuses[i] ? "true (enabled)" : "false (disabled)"}</span>`]);
        }
        return rows;
    }
    if (sel === SEL_SIS) {
        const rows = [["staking verifier", addrSpan(c.target)]];
        const [impls, statuses, setCheck] = abi.decode(["address[]", "bool[]", "bool"], "0x" + c.data.slice(10));
        rows.push(["inner call", "<code>setImplementationsStatuses(address[],bool[],bool)</code>"]);
        for (let i = 0; i < impls.length; i++) {
            rows.push([`implementation[${i}]`, `${addrSpan(impls[i])} <span class="lbl">// status → ${statuses[i] ? "true (whitelisted)" : "false (removed)"}</span>`]);
        }
        rows.push(["setCheck", `<span class="val">${setCheck}</span> <span class="lbl">// ${setCheck ? "whitelist check stays enforced" : "WARN: whitelist check disabled"}</span>`]);
        return rows;
    }
    return [["inner call", `<span class="warn">unexpected inner selector ${esc(sel)} — verify</span>`]];
}
// Decode a bridged entry (requireToPassMessage / sendMessageToChild / sendMessage) down to the inner
// marketplace call, so the HTML shows exactly which factory is disabled on which chain.
function decodeBridged(sel, calldata) {
    const rows = [];
    let packed;
    if (sel === "0xdc8601b3") { // Gnosis: requireToPassMessage(mediator, inner, gas); inner = processMessageFromForeign(bytes)
        const [mediator, inner, gas] = abi.decode(["address", "bytes", "uint256"], "0x" + calldata.slice(10));
        rows.push(["mediator", addrSpan(mediator)]);
        rows.push(["bridge gas", `<span class="val">${gas.toString()}</span>`]);
        if (inner.slice(0, 10) !== SEL_PMF) rows.push(["inner", "<span class=\"warn\">expected processMessageFromForeign</span>"]);
        [packed] = abi.decode(["bytes"], "0x" + inner.slice(10));
    } else if (sel === "0xb4720477") { // Polygon: sendMessageToChild(tunnel, packed)
        const [tunnel, pk] = abi.decode(["address", "bytes"], "0x" + calldata.slice(10));
        rows.push(["mediator (tunnel)", addrSpan(tunnel)]);
        packed = pk;
    } else if (sel === "0x3dbb202b") { // OP-stack: sendMessage(messenger, inner, gas); inner = processMessageFromSource(bytes)
        const [messenger, inner, gas] = abi.decode(["address", "bytes", "uint32"], "0x" + calldata.slice(10));
        rows.push(["mediator", addrSpan(messenger)]);
        rows.push(["min gas", `<span class="val">${gas.toString()}</span>`]);
        if (inner.slice(0, 10) !== SEL_PMS) rows.push(["inner", "<span class=\"warn\">expected processMessageFromSource</span>"]);
        [packed] = abi.decode(["bytes"], "0x" + inner.slice(10));
    }
    const calls = unpackMulticall(packed);
    for (const c of calls) for (const r of decodeInnerCall(c)) rows.push(r);
    return rows;
}

const esc = (s) => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
const addrSpan = (a) => {
    const e = ADDR[lc(a)];
    const url = (EXPLORER[e ? e.chain : 1] || EXPLORER[1]) + a;
    const lbl = e
        ? ` <span class="lbl">// ${esc(e.label)}</span>`
        : " <span class=\"warn\">// UNLABELLED — verify before voting</span>";
    return `<a class="addr" href="${url}" target="_blank" rel="noopener">${esc(a)}</a>${lbl}`;
};

const ZERO = "0x0000000000000000000000000000000000000000";

function decodeEntry(e) {
    const sel = e.calldata.slice(0, 10);
    const sig = SELSIG[sel];
    if (!sig) return { sel, sig: null, rows: [[`<span class="warn">UNKNOWN SELECTOR ${esc(sel)} — do not vote until identified</span>`, ""]] };
    const types = sig.slice(sig.indexOf("(") + 1, -1).split(",");
    const decoded = abi.decode(types, "0x" + e.calldata.slice(10));
    const rows = [];
    if (sel === "0xd5297793") {
        const names = MANAGER_ARGS[lc(e.target)] || ["arg0", "arg1", "dispenser"];
        for (let i = 0; i < 3; i++) {
            const v = decoded[i];
            if (lc(v) === ZERO) {
                rows.push([names[i], `<span class="val">${esc(v)}</span> <span class="lbl">// unchanged (zero)</span>`]);
            } else {
                rows.push([names[i], `${addrSpan(v)} <span class="lbl">// set</span>`]);
            }
        }
    } else if (sel === "0x63096509") {
        const st = decoded[0].toString();
        rows.push(["pauseState", `<span class="val">${st}</span> <span class="lbl">// ${PAUSE_STATE[st] || "?"}</span>`]);
    } else if (sel === "0xdc8601b3" || sel === "0xb4720477" || sel === "0x3dbb202b") {
        for (const r of decodeBridged(sel, e.calldata)) rows.push(r);
    }
    return { sel, sig, rows };
}

const title = process.argv[2] || "Proposal 20 — protocol maintenance";
const dir = __dirname;
const entries = JSON.parse(fs.readFileSync(path.join(dir, "calldata.json"), "utf8"));
const description = fs.readFileSync(path.join(dir, "description.txt"), "utf8");

const targets = entries.map((e) => e.target);
const values = entries.map((e) => e.value);
const calldatas = entries.map((e) => e.calldata);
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
<tr><th>value</th><td><span class="val">${esc(e.value)}</span></td></tr>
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

<div class="box">Nine entries, all <strong>value 0</strong>. Entries 0&ndash;2 are <strong>direct Ethereum</strong> Timelock calls:
(0) set the Tokenomics contract's dispenser manager to the Dispenser proxy <code>0x78Bd94F4…</code>; (1) set the Treasury
contract's dispenser manager to the same proxy (which authorises it for treasury withdrawals); (2) set that Dispenser
proxy's pause state to <code>Unpaused</code> (in 0 and 1 the other manager arguments are zero, left unchanged).
Entries 3&ndash;6 are <strong>bridged</strong> to each chain's governance mediator and retire the Nevermined subscription
mech factories via <code>setMechFactoryStatuses(…, false)</code>: (3) Gnosis (AMB &rarr; HomeMediator), (4) Polygon
(FxRoot &rarr; FxGovernorTunnel), (5) Optimism and (6) Base (OP-stack L1CrossDomainMessenger &rarr; OptimismMessenger);
Base disables two factories (native and USDC), the others one each.
Entries 7&ndash;8 are <strong>bridged</strong> to the Gnosis and Base governance mediators and retire the legacy StakingToken
implementation from each chain's StakingVerifier via <code>setImplementationsStatuses([impl], [false], true)</code>&mdash;the
trailing <code>true</code> keeps the implementations whitelist check enforced. Total ETH value is <strong>0</strong>.</div>

<table>
<tr><th>proposalId</th><td><code>${proposalId}</code></td></tr>
<tr><th>proposalId (uint)</th><td><code>${ethers.BigNumber.from(proposalId).toString()}</code></td></tr>
<tr><th>descriptionHash</th><td><code>${descriptionHash}</code></td></tr>
<tr><th>entries</th><td><span class="val">${entries.length}</span> &mdash; 3 direct L1 + 4 bridged NVM retirement + 2 bridged verifier retirement</td></tr>
<tr><th>total value</th><td><span class="val">0</span> wei</td></tr>
</table>

${body}

<details open><summary><strong>Safe Transaction Builder</strong> &mdash; copy straight in (no whitespace)</summary>
<p class="meta">New transaction &rarr; enter custom data. The proposal carries <strong>no ETH</strong> (value 0); fund the executor separately if the proposal needs it at execution.</p>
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
