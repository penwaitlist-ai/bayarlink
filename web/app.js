/* BayarLink dApp — static frontend for the BayarLink contract on QDay Aevum Testnet.
 *
 * Reads go through the public RPC directly (no wallet needed to view a link or
 * the dashboard of a connected account). Writes (create / approve / pay) go
 * through the visitor's own wallet via window.ethereum.
 *
 * Overrides for local demos: ?contract=0x...&rpc=http://127.0.0.1:8545&chain=31337
 */
"use strict";

const params = new URLSearchParams(location.search);
const CONFIG = {
  // BayarLink contract on Aevum Testnet — set after deployment (see README).
  CONTRACT_ADDRESS: params.get("contract") || "0x0000000000000000000000000000000000000000",
  // Block the contract was deployed at (event scans start here). 0 = scan from genesis.
  START_BLOCK: 0,
  CHAIN_ID: Number(params.get("chain") || 44005),
  RPC_URL: params.get("rpc") || "https://rpc-test.qday.info",
  EXPLORER: "https://explorer-test.qday.info",
  TOKEN: "0x456569838f1d43009A91ebA4263147Afd7233483", // tUSD8 on Aevum Testnet
  TOKEN_DECIMALS: 6,
  TOKEN_SYMBOL: "tUSD8",
};

const BAYARLINK_ABI = [
  "function createLink(uint256 amount, string note) returns (uint256)",
  "function pay(uint256 linkId)",
  "function cancelLink(uint256 linkId)",
  "function getLink(uint256 linkId) view returns (tuple(address payee, uint256 amount, string note, bool paid, address payer, uint64 paidAt, bool cancelled))",
  "function isPaid(uint256 linkId) view returns (bool)",
  "event LinkCreated(uint256 indexed linkId, address indexed payee, uint256 amount, string note)",
  "event LinkPaid(uint256 indexed linkId, address indexed payer, address indexed payee, uint256 amount)",
];
const ERC20_ABI = [
  "function approve(address spender, uint256 amount) returns (bool)",
  "function allowance(address owner, address spender) view returns (uint256)",
  "function balanceOf(address account) view returns (uint256)",
  "function symbol() view returns (string)",
];

const $ = (id) => document.getElementById(id);
const fmt = (units) => {
  const v = Number(ethers.formatUnits(units, CONFIG.TOKEN_DECIMALS));
  return v.toLocaleString("en-US", { maximumFractionDigits: 6 });
};
const short = (a) => (a ? a.slice(0, 6) + "…" + a.slice(-4) : "—");
const configured = () => CONFIG.CONTRACT_ADDRESS !== "0x0000000000000000000000000000000000000000";

let readProvider, readContract, readToken;
let walletProvider, signer, account;

function initRead() {
  readProvider = new ethers.JsonRpcProvider(CONFIG.RPC_URL);
  readContract = new ethers.Contract(CONFIG.CONTRACT_ADDRESS, BAYARLINK_ABI, readProvider);
  readToken = new ethers.Contract(CONFIG.TOKEN, ERC20_ABI, readProvider);
}

async function ensureChain() {
  const target = "0x" + CONFIG.CHAIN_ID.toString(16);
  const current = await window.ethereum.request({ method: "eth_chainId" });
  if (current === target) return;
  try {
    await window.ethereum.request({ method: "wallet_switchEthereumChain", params: [{ chainId: target }] });
  } catch (e) {
    if (e.code === 4902 || /Unrecognized chain/i.test(e.message || "")) {
      await window.ethereum.request({
        method: "wallet_addEthereumChain",
        params: [{
          chainId: target,
          chainName: "QDay Aevum Testnet",
          nativeCurrency: { name: "Test QDAY", symbol: "tQDAY", decimals: 18 },
          rpcUrls: [CONFIG.RPC_URL],
          blockExplorerUrls: [CONFIG.EXPLORER],
        }],
      });
    } else throw e;
  }
}

async function connect() {
  if (!window.ethereum) { alert("No EVM wallet found. Install MetaMask or a compatible wallet."); return; }
  await ensureChain();
  walletProvider = new ethers.BrowserProvider(window.ethereum);
  signer = await walletProvider.getSigner();
  account = await signer.getAddress();
  $("connectBtn").textContent = short(account);
  $("walletInfo").textContent = "Wallet: " + account;
  $("createBtn").disabled = false;
  $("refreshBtn").disabled = false;
  await refreshPayButtons();
  await loadDashboard();
}

// --- pay view ---------------------------------------------------------------
let currentPayId = null;

async function loadPayView(id) {
  currentPayId = id;
  $("payCard").classList.remove("hidden");
  $("homeView").classList.add("hidden");
  const box = $("payDetails");
  if (!configured()) { box.textContent = "Contract not configured yet."; return; }
  try {
    const link = await readContract.getLink(id);
    const status = link.cancelled ? "❌ Cancelled" : link.paid ? "✅ Paid" : "🕓 Awaiting payment";
    box.innerHTML =
      "<p><strong>" + fmt(link.amount) + " " + CONFIG.TOKEN_SYMBOL + "</strong></p>" +
      "<p>Note: " + escapeHtml(link.note || "—") + "</p>" +
      "<p>Pay to: <span class='mono'>" + link.payee + "</span></p>" +
      "<p>Status: " + status + (link.paid ? " · paid by <span class='mono'>" + link.payer + "</span>" : "") + "</p>";
    if (link.paid || link.cancelled) {
      $("approveBtn").disabled = true; $("payBtn").disabled = true;
    }
    await refreshPayButtons();
  } catch (e) {
    box.textContent = "Link #" + id + " not found on this contract.";
  }
}

async function refreshPayButtons() {
  if (currentPayId === null || !signer || !configured()) return;
  try {
    const link = await readContract.getLink(currentPayId);
    if (link.paid || link.cancelled) return;
    const tokenW = new ethers.Contract(CONFIG.TOKEN, ERC20_ABI, signer);
    const allowed = await tokenW.allowance(account, CONFIG.CONTRACT_ADDRESS);
    $("approveBtn").disabled = allowed >= link.amount;
    $("payBtn").disabled = allowed < link.amount;
    $("payStatus").textContent = allowed >= link.amount
      ? "Approved. You can pay now."
      : "Step 1: approve the contract to move exactly " + fmt(link.amount) + " " + CONFIG.TOKEN_SYMBOL + ".";
  } catch (_) { /* read race; ignore */ }
}

// --- create + dashboard -------------------------------------------------------
async function createLink() {
  const amountStr = $("amountInput").value;
  const note = $("noteInput").value.trim();
  if (!amountStr || Number(amountStr) <= 0) { alert("Enter an amount greater than zero."); return; }
  const amount = ethers.parseUnits(amountStr, CONFIG.TOKEN_DECIMALS);
  const contractW = new ethers.Contract(CONFIG.CONTRACT_ADDRESS, BAYARLINK_ABI, signer);
  $("createBtn").disabled = true;
  $("createStatus").textContent = "Waiting for signature…";
  try {
    const tx = await contractW.createLink(amount, note);
    $("createStatus").textContent = "Transaction sent: " + tx.hash + " — waiting for confirmation…";
    const receipt = await tx.wait();
    // The new id is in the LinkCreated log.
    let newId = null;
    for (const log of receipt.logs) {
      try {
        const parsed = readContract.interface.parseLog(log);
        if (parsed && parsed.name === "LinkCreated") newId = parsed.args.linkId;
      } catch (_) {}
    }
    const url = location.origin + location.pathname + location.search + "#/pay/" + newId;
    $("shareUrl").textContent = url;
    $("shareUrl").href = url;
    const qr = qrcode(0, "M");
    qr.addData(url);
    qr.make();
    $("qrBox").innerHTML = qr.createSvgTag({ cellSize: 4, margin: 8 });
    $("createdBox").classList.remove("hidden");
    $("createStatus").textContent = "Link #" + newId + " created. Share the URL or QR code with the payer.";
    await loadDashboard();
  } catch (e) {
    $("createStatus").textContent = "Failed: " + (e.shortMessage || e.message);
  } finally {
    $("createBtn").disabled = false;
  }
}

/* eth_getLogs on Aevum covers at most 1,000 blocks per call — scan in chunks. */
async function getLogsChunked(filter, fromBlock, toBlock) {
  const out = [];
  for (let start = fromBlock; start <= toBlock; start += 1000) {
    const end = Math.min(start + 999, toBlock);
    out.push(...await readProvider.getLogs({ ...filter, fromBlock: start, toBlock: end }));
  }
  return out;
}

async function loadDashboard() {
  if (!account || !configured()) return;
  const list = $("dashList");
  list.innerHTML = "<p class='muted'>Scanning events…</p>";
  try {
    const latest = await readProvider.getBlockNumber();
    const topicPayee = ethers.zeroPadValue(account, 32);
    const logs = await getLogsChunked(
      { address: CONFIG.CONTRACT_ADDRESS, topics: [ethers.id("LinkCreated(uint256,address,uint256,string)"), null, topicPayee] },
      CONFIG.START_BLOCK, latest
    );
    if (!logs.length) { list.innerHTML = "<p class='muted'>No links created by this wallet yet.</p>"; return; }
    const rows = [];
    for (const log of logs) {
      const parsed = readContract.interface.parseLog(log);
      const id = parsed.args.linkId;
      const link = await readContract.getLink(id);
      const status = link.cancelled ? "Cancelled" : link.paid ? "✅ Paid by " + short(link.payer) : "🕓 Open";
      const url = location.origin + location.pathname + location.search + "#/pay/" + id;
      rows.push("<tr><td>#" + id + "</td><td>" + fmt(link.amount) + " " + CONFIG.TOKEN_SYMBOL + "</td><td>" +
        escapeHtml(link.note || "—") + "</td><td>" + status + "</td><td><a href='" + url + "'>open</a></td></tr>");
    }
    list.innerHTML = "<table><tr><th>Id</th><th>Amount</th><th>Note</th><th>Status</th><th></th></tr>" + rows.join("") + "</table>";
  } catch (e) {
    list.innerHTML = "<p class='muted'>Could not load events: " + escapeHtml(e.shortMessage || e.message) + "</p>";
  }
}

function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
}

// --- wire up ------------------------------------------------------------------
window.addEventListener("DOMContentLoaded", () => {
  if (configured()) {
    initRead();
    $("contractAddr").textContent = CONFIG.CONTRACT_ADDRESS;
    $("contractLinks").innerHTML =
      "<a href='" + CONFIG.EXPLORER + "/address/" + CONFIG.CONTRACT_ADDRESS + "' target='_blank' rel='noopener'>View on Aevum Explorer</a>" +
      " · token tUSD8 <a href='" + CONFIG.EXPLORER + "/address/" + CONFIG.TOKEN + "' target='_blank' rel='noopener'>" + short(CONFIG.TOKEN) + "</a>";
  } else {
    $("contractAddr").textContent = "Deployment pending — see the project README for status.";
  }
  $("connectBtn").addEventListener("click", connect);
  $("createBtn").addEventListener("click", createLink);
  $("refreshBtn").addEventListener("click", loadDashboard);
  $("approveBtn").addEventListener("click", async () => {
    const link = await readContract.getLink(currentPayId);
    const tokenW = new ethers.Contract(CONFIG.TOKEN, ERC20_ABI, signer);
    $("payStatus").textContent = "Approving…";
    const tx = await tokenW.approve(CONFIG.CONTRACT_ADDRESS, link.amount);
    await tx.wait();
    await refreshPayButtons();
  });
  $("payBtn").addEventListener("click", async () => {
    const contractW = new ethers.Contract(CONFIG.CONTRACT_ADDRESS, BAYARLINK_ABI, signer);
    $("payStatus").textContent = "Paying…";
    const tx = await contractW.pay(currentPayId);
    await tx.wait();
    $("payStatus").textContent = "Paid! Reloading…";
    await loadPayView(currentPayId);
  });
  const m = location.hash.match(/^#\/pay\/(\d+)$/);
  if (m) loadPayView(BigInt(m[1]));
  window.addEventListener("hashchange", () => {
    const mm = location.hash.match(/^#\/pay\/(\d+)$/);
    if (mm) loadPayView(BigInt(mm[1]));
    else { $("payCard").classList.add("hidden"); $("homeView").classList.remove("hidden"); currentPayId = null; }
  });
});
