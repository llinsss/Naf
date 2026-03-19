const functions = require("firebase-functions");
const admin      = require("firebase-admin");
const { ethers } = require("ethers");
const axios      = require("axios");

admin.initializeApp();
const db = admin.firestore();

// ─── Runtime config ───────────────────────────────────────────────────────────
// Set via: firebase functions:config:set nafchain.rpc_url="..." etc.
const RPC_URL        = functions.config().nafchain?.rpc_url     || "https://rpc-mumbai.maticvigil.com";
const PRIVATE_KEY    = functions.config().nafchain?.private_key || "";
const CONTRACT_ADDR  = functions.config().nafchain?.contract    || "";
const INFURA_PROJECT = functions.config().infura?.project_id    || "";
const INFURA_SECRET  = functions.config().infura?.secret        || "";

// ─── Minimal ABI — matches NafChain.sol (ERC-721 version) ────────────────────
const ABI = [
  // Write functions called by the backend relay
  "function registerDrugPack(uint256 tokenId, string nafdacRegNumber, string batchNumber, uint256 manufactureDate, uint256 expiryDate, string ipfsMetadataHash, address initialOwner) external",
  "function approveByNAFDAC(uint256 tokenId) external",
  "function recallBatch(string batchNumber, string reason) external",
  "function transferInSupplyChain(uint256 tokenId, address to, string location, string notes) external",
  // Events indexed by the scheduler
  "event SuspiciousScan(uint256 indexed tokenId, address indexed scanner, uint256 timestamp)",
  "event DrugRecalled(uint256 indexed tokenId, string batch, string reason)",
];

function getContract() {
  const provider = new ethers.JsonRpcProvider(RPC_URL);
  const wallet   = new ethers.Wallet(PRIVATE_KEY, provider);
  return new ethers.Contract(CONTRACT_ADDR, ABI, wallet);
}

// ─── Compute tokenId — mirrors Solidity keccak256(abi.encodePacked(serial, batch)) ──
function computeTokenId(serial, batchNumber) {
  return ethers.toBigInt(
    ethers.keccak256(ethers.solidityPacked(["string", "string"], [serial, batchNumber]))
  );
}

// ─── Upload JSON metadata to IPFS via Infura ──────────────────────────────────
async function uploadToIPFS(data) {
  const auth = Buffer.from(`${INFURA_PROJECT}:${INFURA_SECRET}`).toString("base64");
  const res  = await axios.post(
    "https://ipfs.infura.io:5001/api/v0/add",
    Buffer.from(JSON.stringify(data)),
    { headers: { Authorization: `Basic ${auth}`, "Content-Type": "application/octet-stream" } }
  );
  return res.data.Hash; // IPFS CID
}

// ─── registerBatch ────────────────────────────────────────────────────────────
// Called by the Flutter manufacturer portal.
// Registers each pack individually (registerDrugPack takes one tokenId at a time).
exports.registerBatch = functions
  .runWith({ timeoutSeconds: 540, memory: "512MB" })
  .https.onRequest(async (req, res) => {
    if (req.method !== "POST") return res.status(405).send("Method Not Allowed");

    const { serials, nafdacNumber, drugName, batchNumber, expiryDate } = req.body;
    if (!serials?.length || !nafdacNumber || !drugName || !batchNumber || !expiryDate) {
      return res.status(400).json({ error: "Missing required fields" });
    }

    try {
      // 1. Upload batch metadata to IPFS
      const ipfsCid = await uploadToIPFS({
        drugName, nafdacNumber, batchNumber, expiryDate,
        totalPacks: serials.length,
        generatedAt: new Date().toISOString(),
      });

      // 2. Register each pack on-chain in chunks to avoid tx gas limits
      const contract  = getContract();
      const nowTs     = Math.floor(Date.now() / 1000);
      const tokenIds  = [];
      const CHUNK     = 50; // registerDrugPack is one tx per pack; batch in parallel chunks

      for (let i = 0; i < serials.length; i += CHUNK) {
        const chunk = serials.slice(i, i + CHUNK);
        await Promise.all(chunk.map(async (serial) => {
          const tokenId = computeTokenId(serial, batchNumber);
          const tx = await contract.registerDrugPack(
            tokenId,
            nafdacNumber,
            batchNumber,
            nowTs,
            expiryDate,
            ipfsCid,
            await contract.runner.getAddress() // manufacturer = relay wallet
          );
          await tx.wait();
          tokenIds.push(tokenId.toString());
        }));
        console.log(`Registered ${Math.min(i + CHUNK, serials.length)}/${serials.length} packs`);
      }

      // 3. Store batch record in Firestore for the admin dashboard
      await db.collection("batches").add({
        drugName,
        nafdacNumber,
        batchNumber,
        packCount: serials.length,
        ipfsCid,
        approved: false,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      return res.json({ tokenIds, ipfsCid });
    } catch (err) {
      console.error("registerBatch error:", err);
      return res.status(500).json({ error: err.message });
    }
  });

// ─── relayTransfer ────────────────────────────────────────────────────────────
// Called by supply-chain actors (distributor / wholesaler / pharmacy).
// In production: verify Firebase Auth JWT before executing.
exports.relayTransfer = functions.https.onRequest(async (req, res) => {
  if (req.method !== "POST") return res.status(405).send("Method Not Allowed");

  const { tokenId, toAddress, location, notes } = req.body;
  if (!tokenId || !toAddress || !location) {
    return res.status(400).json({ error: "tokenId, toAddress, and location are required" });
  }

  try {
    const contract = getContract();
    const tx = await contract.transferInSupplyChain(
      BigInt(tokenId),
      toAddress,
      location,
      notes || ""
    );
    await tx.wait();
    return res.json({ success: true, txHash: tx.hash });
  } catch (err) {
    console.error("relayTransfer error:", err);
    return res.status(500).json({ error: err.message });
  }
});

// ─── recallBatch ──────────────────────────────────────────────────────────────
// Called from the NAFDAC admin dashboard.
exports.recallBatch = functions.https.onRequest(async (req, res) => {
  if (req.method !== "POST") return res.status(405).send("Method Not Allowed");

  const { batchNumber, reason } = req.body;
  if (!batchNumber || !reason) {
    return res.status(400).json({ error: "batchNumber and reason are required" });
  }

  try {
    const contract = getContract();
    const tx = await contract.recallBatch(batchNumber, reason);
    await tx.wait();

    // Mirror recall in Firestore
    const snap = await db.collection("batches")
      .where("batchNumber", "==", batchNumber).limit(1).get();
    if (!snap.empty) {
      await snap.docs[0].ref.update({ recalled: true, recallReason: reason,
        recalledAt: admin.firestore.FieldValue.serverTimestamp() });
    }
    await db.collection("recalls").add({
      batchNumber, reason,
      recalledAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    return res.json({ success: true, txHash: tx.hash });
  } catch (err) {
    console.error("recallBatch error:", err);
    return res.status(500).json({ error: err.message });
  }
});

// ─── Mock NAFDAC registry lookup ──────────────────────────────────────────────
// TODO: Replace with real NAFDAC API endpoint when available.
exports.verifyNafdac = functions.https.onRequest(async (req, res) => {
  const { nafdacNumber } = req.query;
  if (!nafdacNumber) return res.status(400).json({ error: "nafdacNumber required" });

  // Mock rule: A7-xxxx and B3-xxxx prefixes are valid
  const valid = /^(A7|B3)-\d{4}[A-Z]$/.test(String(nafdacNumber));
  return res.json({
    valid,
    nafdacNumber,
    registeredName: valid ? "Approved Drug" : null,
    message: valid
      ? "Registration verified with NAFDAC"
      : "Not found in NAFDAC registry",
  });
});

// ─── Scheduled: index SuspiciousScan events into Firestore ───────────────────
// Runs every 5 minutes; picks up events from the last ~150 blocks (~5 min on Polygon).
exports.indexSuspiciousScans = functions.pubsub
  .schedule("every 5 minutes")
  .onRun(async () => {
    const provider = new ethers.JsonRpcProvider(RPC_URL);
    const contract = new ethers.Contract(CONTRACT_ADDR, ABI, provider);
    const latest   = await provider.getBlockNumber();
    const from     = latest - 150;

    const events = await contract.queryFilter(
      contract.filters.SuspiciousScan(), from, latest
    );

    const batch = db.batch();
    for (const e of events) {
      const docId = `${e.transactionHash}-${e.index}`;
      batch.set(db.collection("suspicious_scans").doc(docId), {
        tokenId:   e.args.tokenId.toString(),
        scanner:   e.args.scanner,
        timestamp: new Date(Number(e.args.timestamp) * 1000),
        txHash:    e.transactionHash,
        blockNumber: e.blockNumber,
      }, { merge: true });
    }
    await batch.commit();
    console.log(`Indexed ${events.length} suspicious scan(s).`);
  });
