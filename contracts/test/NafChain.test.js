const { expect } = require("chai");
const { ethers }  = require("hardhat");

describe("NafChain", function () {
  let nafchain;
  let owner, nafdac, manufacturer, distributor, wholesaler, pharmacy, buyer;

  // ── Shared test data ────────────────────────────────────────────────────────
  const DRUG_NAME    = "Panadol Extra 500mg";
  const NAFDAC_REG   = "A7-0001L";
  const BATCH        = "BATCH-2024-001";
  const SERIAL       = "PAC-0000001";
  const IPFS_HASH    = "QmTestHash123";
  const FUTURE_EXPIRY = Math.floor(Date.now() / 1000) + 60 * 60 * 24 * 365; // +1 year
  const PAST_EXPIRY   = Math.floor(Date.now() / 1000) - 1;                   // already expired

  // Deterministic tokenId — mirrors the contract's keccak256(serial + batch) pattern.
  // In registerDrugPack the caller supplies the tokenId directly, so we just use a fixed one.
  const TOKEN_ID = ethers.toBigInt(
    ethers.keccak256(ethers.solidityPacked(["string", "string"], [SERIAL, BATCH]))
  );

  const MANUFACTURER_ROLE = ethers.keccak256(ethers.toUtf8Bytes("MANUFACTURER_ROLE"));
  const DISTRIBUTOR_ROLE  = ethers.keccak256(ethers.toUtf8Bytes("DISTRIBUTOR_ROLE"));
  const NAFDAC_ROLE       = ethers.keccak256(ethers.toUtf8Bytes("NAFDAC_ROLE"));

  beforeEach(async () => {
    [owner, nafdac, manufacturer, distributor, wholesaler, pharmacy, buyer] =
      await ethers.getSigners();

    const NafChain = await ethers.getContractFactory("NafChain");
    nafchain = await NafChain.deploy(nafdac.address);

    // Grant roles
    await nafchain.grantRole(MANUFACTURER_ROLE, manufacturer.address);
    await nafchain.grantRole(DISTRIBUTOR_ROLE,  distributor.address);
  });

  // ── Helper: register + approve a pack ──────────────────────────────────────
  async function registerAndApprove(expiry = FUTURE_EXPIRY) {
    await nafchain.connect(manufacturer).registerDrugPack(
      TOKEN_ID, NAFDAC_REG, BATCH,
      Math.floor(Date.now() / 1000), expiry,
      IPFS_HASH, manufacturer.address
    );
    await nafchain.connect(nafdac).approveByNAFDAC(TOKEN_ID);
  }

  // ── registerDrugPack ────────────────────────────────────────────────────────
  describe("registerDrugPack", () => {
    it("mints token and emits DrugRegistered", async () => {
      await expect(
        nafchain.connect(manufacturer).registerDrugPack(
          TOKEN_ID, NAFDAC_REG, BATCH,
          Math.floor(Date.now() / 1000), FUTURE_EXPIRY,
          IPFS_HASH, manufacturer.address
        )
      )
        .to.emit(nafchain, "DrugRegistered")
        .withArgs(TOKEN_ID, manufacturer.address, NAFDAC_REG, BATCH);
    });

    it("sets manufacturer as ERC-721 owner", async () => {
      await nafchain.connect(manufacturer).registerDrugPack(
        TOKEN_ID, NAFDAC_REG, BATCH,
        Math.floor(Date.now() / 1000), FUTURE_EXPIRY,
        IPFS_HASH, manufacturer.address
      );
      expect(await nafchain.ownerOf(TOKEN_ID)).to.equal(manufacturer.address);
    });

    it("reverts on duplicate tokenId", async () => {
      await nafchain.connect(manufacturer).registerDrugPack(
        TOKEN_ID, NAFDAC_REG, BATCH,
        Math.floor(Date.now() / 1000), FUTURE_EXPIRY,
        IPFS_HASH, manufacturer.address
      );
      await expect(
        nafchain.connect(manufacturer).registerDrugPack(
          TOKEN_ID, NAFDAC_REG, BATCH,
          Math.floor(Date.now() / 1000), FUTURE_EXPIRY,
          IPFS_HASH, manufacturer.address
        )
      ).to.be.revertedWith("NafChain: tokenId already minted");
    });

    it("reverts when expiry is in the past", async () => {
      await expect(
        nafchain.connect(manufacturer).registerDrugPack(
          TOKEN_ID, NAFDAC_REG, BATCH,
          Math.floor(Date.now() / 1000), PAST_EXPIRY,
          IPFS_HASH, manufacturer.address
        )
      ).to.be.revertedWith("NafChain: expiry date in the past");
    });

    it("reverts for unauthorized caller", async () => {
      await expect(
        nafchain.connect(buyer).registerDrugPack(
          TOKEN_ID, NAFDAC_REG, BATCH,
          Math.floor(Date.now() / 1000), FUTURE_EXPIRY,
          IPFS_HASH, buyer.address
        )
      ).to.be.revertedWith("NafChain: caller lacks MANUFACTURER or NAFDAC role");
    });
  });

  // ── approveByNAFDAC ─────────────────────────────────────────────────────────
  describe("approveByNAFDAC", () => {
    it("sets nafdacApproved and emits NAFDACApproved", async () => {
      await nafchain.connect(manufacturer).registerDrugPack(
        TOKEN_ID, NAFDAC_REG, BATCH,
        Math.floor(Date.now() / 1000), FUTURE_EXPIRY,
        IPFS_HASH, manufacturer.address
      );
      await expect(nafchain.connect(nafdac).approveByNAFDAC(TOKEN_ID))
        .to.emit(nafchain, "NAFDACApproved")
        .withArgs(TOKEN_ID, nafdac.address);

      const info = await nafchain.getDrugInfo(TOKEN_ID);
      expect(info.nafdacApproved).to.equal(true);
    });

    it("reverts for non-NAFDAC caller", async () => {
      await nafchain.connect(manufacturer).registerDrugPack(
        TOKEN_ID, NAFDAC_REG, BATCH,
        Math.floor(Date.now() / 1000), FUTURE_EXPIRY,
        IPFS_HASH, manufacturer.address
      );
      await expect(
        nafchain.connect(manufacturer).approveByNAFDAC(TOKEN_ID)
      ).to.be.reverted;
    });
  });

  // ── verify ──────────────────────────────────────────────────────────────────
  describe("verify", () => {
    it("returns isGenuine=false before NAFDAC approval", async () => {
      await nafchain.connect(manufacturer).registerDrugPack(
        TOKEN_ID, NAFDAC_REG, BATCH,
        Math.floor(Date.now() / 1000), FUTURE_EXPIRY,
        IPFS_HASH, manufacturer.address
      );
      const s = await nafchain.verify(TOKEN_ID);
      expect(s.isGenuine).to.equal(false);
    });

    it("returns isGenuine=true after approval", async () => {
      await registerAndApprove();
      const s = await nafchain.verify(TOKEN_ID);
      expect(s.isGenuine).to.equal(true);
      expect(s.isExpired).to.equal(false);
      expect(s.isRecalled).to.equal(false);
    });

    it("returns all-false for non-existent token", async () => {
      const s = await nafchain.verify(999999999n);
      expect(s.isGenuine).to.equal(false);
      expect(s.currentOwner).to.equal(ethers.ZeroAddress);
    });

    it("returns isRecalled=true after recall", async () => {
      await registerAndApprove();
      await nafchain.connect(nafdac).recallBatch(BATCH, "Contamination");
      const s = await nafchain.verify(TOKEN_ID);
      expect(s.isGenuine).to.equal(false);
      expect(s.isRecalled).to.equal(true);
    });
  });

  // ── transferInSupplyChain ───────────────────────────────────────────────────
  describe("transferInSupplyChain", () => {
    it("transfers ownership and appends history", async () => {
      await registerAndApprove();

      await expect(
        nafchain.connect(manufacturer).transferInSupplyChain(
          TOKEN_ID, distributor.address, "Lagos Hub", "Cold-chain intact"
        )
      )
        .to.emit(nafchain, "OwnershipTransferredInChain")
        .withArgs(TOKEN_ID, manufacturer.address, distributor.address, anyValue, "Lagos Hub");

      expect(await nafchain.ownerOf(TOKEN_ID)).to.equal(distributor.address);

      const history = await nafchain.getHistory(TOKEN_ID);
      expect(history.length).to.equal(2); // genesis + this transfer
      expect(history[1].to).to.equal(distributor.address);
      expect(history[1].location).to.equal("Lagos Hub");
    });

    it("reverts if pack is recalled", async () => {
      await registerAndApprove();
      await nafchain.connect(nafdac).recallBatch(BATCH, "Safety issue");
      await expect(
        nafchain.connect(manufacturer).transferInSupplyChain(
          TOKEN_ID, distributor.address, "Lagos", ""
        )
      ).to.be.revertedWith("NafChain: pack has been recalled");
    });

    it("reverts if caller is not owner or approved", async () => {
      await registerAndApprove();
      await expect(
        nafchain.connect(buyer).transferInSupplyChain(
          TOKEN_ID, distributor.address, "Lagos", ""
        )
      ).to.be.revertedWith("NafChain: caller is not owner nor approved");
    });
  });

  // ── recallBatch ─────────────────────────────────────────────────────────────
  describe("recallBatch", () => {
    it("recalls all tokens in batch and emits DrugRecalled", async () => {
      await registerAndApprove();
      await expect(nafchain.connect(nafdac).recallBatch(BATCH, "Contamination"))
        .to.emit(nafchain, "DrugRecalled")
        .withArgs(TOKEN_ID, BATCH, "Contamination");

      const info = await nafchain.getDrugInfo(TOKEN_ID);
      expect(info.recalled).to.equal(true);
      expect(info.recallReason).to.equal("Contamination");
    });

    it("manufacturer can also recall their own batch", async () => {
      await registerAndApprove();
      await expect(
        nafchain.connect(manufacturer).recallBatch(BATCH, "Voluntary recall")
      ).to.emit(nafchain, "DrugRecalled");
    });

    it("reverts for unauthorized caller", async () => {
      await registerAndApprove();
      await expect(
        nafchain.connect(buyer).recallBatch(BATCH, "Fake recall")
      ).to.be.revertedWith("NafChain: caller lacks NAFDAC or MANUFACTURER role");
    });

    it("reverts with empty reason", async () => {
      await registerAndApprove();
      await expect(
        nafchain.connect(nafdac).recallBatch(BATCH, "")
      ).to.be.revertedWith("NafChain: recall reason required");
    });

    it("is idempotent — double recall does not revert", async () => {
      await registerAndApprove();
      await nafchain.connect(nafdac).recallBatch(BATCH, "First recall");
      await expect(
        nafchain.connect(nafdac).recallBatch(BATCH, "Second recall")
      ).to.not.be.reverted;
    });
  });

  // ── getBatchTokens ──────────────────────────────────────────────────────────
  describe("getBatchTokens", () => {
    it("returns tokenIds registered under a batch", async () => {
      await nafchain.connect(manufacturer).registerDrugPack(
        TOKEN_ID, NAFDAC_REG, BATCH,
        Math.floor(Date.now() / 1000), FUTURE_EXPIRY,
        IPFS_HASH, manufacturer.address
      );
      const tokens = await nafchain.getBatchTokens(BATCH);
      expect(tokens.length).to.equal(1);
      expect(tokens[0]).to.equal(TOKEN_ID);
    });
  });

  // ── verifyScan (non-view, emits SuspiciousScan) ─────────────────────────────
  describe("verifyScan", () => {
    it("emits SuspiciousScan for unknown token", async () => {
      await expect(nafchain.connect(buyer).verifyScan(999999999n))
        .to.emit(nafchain, "SuspiciousScan")
        .withArgs(999999999n, buyer.address, anyValue);
    });

    it("does NOT emit SuspiciousScan for genuine pack", async () => {
      await registerAndApprove();
      await expect(nafchain.connect(buyer).verifyScan(TOKEN_ID))
        .to.not.emit(nafchain, "SuspiciousScan");
    });
  });

  // ── supportsInterface ───────────────────────────────────────────────────────
  describe("supportsInterface", () => {
    it("supports ERC-721 interface", async () => {
      expect(await nafchain.supportsInterface("0x80ac58cd")).to.equal(true);
    });
    it("supports AccessControl interface", async () => {
      expect(await nafchain.supportsInterface("0x7965db0b")).to.equal(true);
    });
  });
});

// anyValue helper (Hardhat chai matchers)
const { anyValue } = require("@nomicfoundation/hardhat-chai-matchers/withArgs");
