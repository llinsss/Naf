/**
 * NafChain Test Data Seeder — Nigerian Pharmaceutical Products
 *
 * Aligns with the ERC-721 NafChain contract:
 *   - registerDrugPack(tokenId, nafdacRegNumber, batchNumber, manufactureDate,
 *                      expiryDate, ipfsMetadataHash, initialOwner)
 *   - approveByNAFDAC(tokenId)
 *
 * Run:
 *   cd contracts
 *   node scripts/seed_testdata.js
 *
 * Requires DEPLOYER_PRIVATE_KEY and MUMBAI_RPC_URL in contracts/.env
 */

require("dotenv").config();
const { ethers } = require("ethers");
const fs = require("fs");

const { address, abi } = JSON.parse(
  fs.readFileSync("../flutter_app/assets/nafchain_abi.json", "utf8")
);

// ── Test drug catalogue ────────────────────────────────────────────────────────
const DRUGS = [
  {
    drugName:     "Panadol Extra 500mg",
    nafdacReg:    "A7-0001L",
    batchNumber:  "BATCH-PAN-2024-001",
    packCount:    10,
    expiryMonths: 24,
  },
  {
    drugName:     "Augmentin 625mg Tablets",
    nafdacReg:    "A7-0042K",
    batchNumber:  "BATCH-AUG-2024-001",
    packCount:    10,
    expiryMonths: 18,
  },
  {
    drugName:     "Coartem 80/480mg (Artemether/Lumefantrine)",
    nafdacReg:    "B3-0017M",
    batchNumber:  "BATCH-COA-2024-001",
    packCount:    10,
    expiryMonths: 36,
  },
  {
    drugName:     "Lonart DS Tablets",
    nafdacReg:    "B3-0023P",
    batchNumber:  "BATCH-LON-2024-001",
    packCount:    10,
    expiryMonths: 24,
  },
  {
    drugName:     "Amoxicillin 500mg Capsules",
    nafdacReg:    "A7-0089R",
    batchNumber:  "BATCH-AMX-2024-001",
    packCount:    10,
    expiryMonths: 24,
  },
];

// ── Mirrors the contract's tokenId derivation ──────────────────────────────────
function computeTokenId(serial, batchNumber) {
  return ethers.toBigInt(
    ethers.keccak256(ethers.solidityPacked(["string", "string"], [serial, batchNumber]))
  );
}

async function main() {
  const provider = new ethers.JsonRpcProvider(process.env.MUMBAI_RPC_URL);
  const wallet   = new ethers.Wallet(process.env.DEPLOYER_PRIVATE_KEY, provider);
  const contract = new ethers.Contract(address, abi, wallet);

  console.log("Seeding NafChain test data on Mumbai testnet...\n");
  console.log("Deployer / manufacturer:", wallet.address);

  const allTokenIds = {};
  const nowTs = Math.floor(Date.now() / 1000);

  for (const drug of DRUGS) {
    console.log(`\n── ${drug.drugName} ──`);

    const expiryTs = nowTs + drug.expiryMonths * 30 * 24 * 3600;
    const tokenIds = [];

    // Register each pack individually (registerDrugPack takes one tokenId at a time)
    for (let i = 1; i <= drug.packCount; i++) {
      const serial  = `${drug.batchNumber}-${String(i).padStart(7, "0")}`;
      const tokenId = computeTokenId(serial, drug.batchNumber);

      process.stdout.write(`  Minting pack ${i}/${drug.packCount} (${serial})... `);

      const tx = await contract.registerDrugPack(
        tokenId,
        drug.nafdacReg,
        drug.batchNumber,
        nowTs,          // manufactureDate
        expiryTs,       // expiryDate
        "QmTestIPFSHash123456789",
        wallet.address  // initialOwner = manufacturer
      );
      await tx.wait();
      console.log(`✓  TX: ${tx.hash}`);
      tokenIds.push(tokenId);
    }

    // NAFDAC approve each token individually
    console.log(`  Approving ${tokenIds.length} packs via approveByNAFDAC...`);
    for (const tokenId of tokenIds) {
      const tx = await contract.approveByNAFDAC(tokenId);
      await tx.wait();
    }
    console.log(`  ✓ All packs approved.`);

    allTokenIds[drug.batchNumber] = tokenIds.map(t => t.toString());
  }

  // ── Save token IDs for QR generation and manual testing ─────────────────────
  fs.writeFileSync(
    "./test_token_ids.json",
    JSON.stringify(allTokenIds, null, 2)
  );

  console.log("\n✅ All test data seeded!");
  console.log("Token IDs saved to contracts/test_token_ids.json\n");

  // ── Print scan test table ────────────────────────────────────────────────────
  console.log("QR Scan Test Table:");
  console.log("─".repeat(70));
  for (const [batch, ids] of Object.entries(allTokenIds)) {
    const drug = DRUGS.find(d => d.batchNumber === batch);
    console.log(`  Drug   : ${drug.drugName}`);
    console.log(`  Batch  : ${batch}`);
    console.log(`  Token  : ${ids[0]}`);
    console.log(`  Result : ✅ GENUINE`);
    console.log("─".repeat(70));
  }
  console.log("  Token  : 999999999  →  ❌ FAKE (not registered)");
}

main().catch(console.error);
