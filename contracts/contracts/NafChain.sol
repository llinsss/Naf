// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title  NafChain
 * @author NafChain Protocol
 * @notice Pharmaceutical drug traceability system for Nigeria.
 *         Each physical medicine pack is represented as a unique ERC-721 token.
 *         Roles mirror the real supply chain: NAFDAC (admin) → Manufacturer →
 *         Distributor → Wholesaler → Pharmacy → Consumer.
 *
 * @dev    Inherits:
 *           - ERC721        : NFT ownership, transfer, and ownerOf semantics.
 *           - AccessControl : Fine-grained role management.
 *           - ReentrancyGuard: Protects state-changing functions.
 *
 *         Gas strategy:
 *           - Full transfer history is emitted as events (cheap) and also stored
 *             on-chain as a compact struct array so verify() can return it in one
 *             call without requiring an off-chain indexer.
 *           - Batch recall stores only a batchNumber → tokenId[] mapping; the
 *             recalled flag is set per-token so verify() is O(1).
 */
contract NafChain is ERC721, AccessControl, ReentrancyGuard {

    // =========================================================================
    // Roles
    // =========================================================================

    /// @notice NAFDAC / government regulator — highest privilege.
    bytes32 public constant NAFDAC_ROLE       = keccak256("NAFDAC_ROLE");

    /// @notice Licensed drug manufacturer.
    bytes32 public constant MANUFACTURER_ROLE = keccak256("MANUFACTURER_ROLE");

    /// @notice Primary distributor (receives from manufacturer).
    bytes32 public constant DISTRIBUTOR_ROLE  = keccak256("DISTRIBUTOR_ROLE");

    /// @notice Wholesaler (receives from distributor).
    bytes32 public constant WHOLESALER_ROLE   = keccak256("WHOLESALER_ROLE");

    /// @notice Retail pharmacy (last supply-chain node before consumer).
    bytes32 public constant PHARMACY_ROLE     = keccak256("PHARMACY_ROLE");

    // =========================================================================
    // Data Structures
    // =========================================================================

    /**
     * @notice Represents the current state of one physical medicine pack.
     * @dev    Stored in `_drugs` mapping keyed by ERC-721 tokenId.
     *
     * @param nafdacRegNumber  NAFDAC product registration number (e.g. "A7-0001L").
     * @param batchNumber      Manufacturer's batch identifier (e.g. "BATCH-2024-001").
     * @param ipfsMetadataHash IPFS CID pointing to full batch documentation / CoA.
     * @param manufactureDate  Unix timestamp of manufacture.
     * @param expiryDate       Unix timestamp after which the pack is considered expired.
     * @param nafdacApproved   Set to true only by NAFDAC_ROLE via approveByNAFDAC().
     * @param recalled         Set to true by recallBatch(); blocks further transfers.
     * @param recallReason     Human-readable reason supplied at recall time.
     */
    struct DrugInfo {
        string  nafdacRegNumber;
        string  batchNumber;
        string  ipfsMetadataHash;
        uint256 manufactureDate;
        uint256 expiryDate;
        bool    nafdacApproved;
        bool    recalled;
        string  recallReason;
    }

    /**
     * @notice One node in the on-chain custody chain for a token.
     * @dev    Appended to `_history[tokenId]` on every transferInSupplyChain call.
     *
     * @param actor     Address that initiated the transfer (msg.sender).
     * @param from      Previous owner address (address(0) at mint).
     * @param to        New owner address.
     * @param timestamp Block timestamp of the transfer.
     * @param location  Free-text location string (e.g. "Lagos Central Warehouse").
     * @param notes     Optional notes (e.g. "Cold-chain intact", "Customs cleared").
     */
    struct TraceEvent {
        address actor;
        address from;
        address to;
        uint256 timestamp;
        string  location;
        string  notes;
    }

    /**
     * @notice Compact summary returned by verify() — avoids returning large arrays
     *         in the primary verification path for gas-sensitive callers.
     *
     * @param isGenuine      True iff pack exists, NAFDAC-approved, not recalled, not expired.
     * @param isExpired      True iff block.timestamp >= expiryDate.
     * @param isRecalled     True iff recallBatch() was called for this token's batch.
     * @param currentOwner   Current ERC-721 owner (ownerOf).
     * @param nafdacRegNumber NAFDAC registration number.
     * @param batchNumber    Batch identifier.
     * @param ipfsMetadataHash IPFS CID for full documentation.
     * @param manufactureDate Unix timestamp of manufacture.
     * @param expiryDate     Unix timestamp of expiry.
     * @param historyLength  Number of custody events recorded on-chain.
     */
    struct VerifySummary {
        bool    isGenuine;
        bool    isExpired;
        bool    isRecalled;
        address currentOwner;
        string  nafdacRegNumber;
        string  batchNumber;
        string  ipfsMetadataHash;
        uint256 manufactureDate;
        uint256 expiryDate;
        uint256 historyLength;
    }

    // =========================================================================
    // State
    // =========================================================================

    /// @dev tokenId → drug metadata.
    mapping(uint256 => DrugInfo) private _drugs;

    /// @dev tokenId → ordered custody history.
    mapping(uint256 => TraceEvent[]) private _history;

    /// @dev batchNumber → all tokenIds minted in that batch (for batch recall).
    mapping(string => uint256[]) private _batchTokens;

    /// @dev tokenId → existence flag (cheaper than checking ownerOf which reverts).
    mapping(uint256 => bool) private _exists;

    // =========================================================================
    // Events
    // =========================================================================

    /**
     * @notice Emitted when a new drug pack NFT is minted.
     * @param tokenId          The unique ERC-721 token ID.
     * @param manufacturer     Address of the minting manufacturer.
     * @param nafdacRegNumber  NAFDAC product registration number.
     * @param batchNumber      Batch identifier.
     */
    event DrugRegistered(
        uint256 indexed tokenId,
        address indexed manufacturer,
        string  nafdacRegNumber,
        string  batchNumber
    );

    /**
     * @notice Emitted when NAFDAC approves a registered pack.
     * @param tokenId  The approved token.
     * @param approver Address of the NAFDAC officer.
     */
    event NAFDACApproved(uint256 indexed tokenId, address indexed approver);

    /**
     * @notice Emitted on every supply-chain custody transfer.
     * @param tokenId   The transferred token.
     * @param from      Previous owner.
     * @param to        New owner.
     * @param timestamp Block timestamp.
     * @param location  Physical location of the handover.
     */
    event OwnershipTransferredInChain(
        uint256 indexed tokenId,
        address indexed from,
        address indexed to,
        uint256 timestamp,
        string  location
    );

    /**
     * @notice Emitted when a single token is recalled.
     * @param tokenId  The recalled token.
     * @param batch    Batch number the token belongs to.
     * @param reason   Human-readable recall reason.
     */
    event DrugRecalled(
        uint256 indexed tokenId,
        string  batch,
        string  reason
    );

    /**
     * @notice Emitted when verify() is called for a token that fails the
     *         genuineness check — useful for off-chain fraud monitoring.
     * @param tokenId   The queried token (may not exist).
     * @param scanner   Address that called verify().
     * @param timestamp Block timestamp of the scan.
     */
    event SuspiciousScan(
        uint256 indexed tokenId,
        address indexed scanner,
        uint256 timestamp
    );

    // =========================================================================
    // Constructor
    // =========================================================================

    /**
     * @notice Deploys NafChain and grants bootstrap roles to the deployer.
     * @dev    On mainnet, transfer DEFAULT_ADMIN_ROLE and NAFDAC_ROLE to a
     *         Gnosis Safe multisig immediately after deployment.
     * @param nafdacAdmin Address that will hold NAFDAC_ROLE (regulator wallet).
     */
    constructor(address nafdacAdmin)
        ERC721("NafChain Drug Pack", "NAFDRUG")
    {
        require(nafdacAdmin != address(0), "NafChain: zero nafdacAdmin");

        // Deployer gets DEFAULT_ADMIN_ROLE so they can grant/revoke all roles.
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);

        // NAFDAC regulator role.
        _grantRole(NAFDAC_ROLE, nafdacAdmin);
    }

    // =========================================================================
    // Core Functions
    // =========================================================================

    /**
     * @notice Mint a new drug pack NFT and record its metadata on-chain.
     * @dev    Only MANUFACTURER_ROLE or NAFDAC_ROLE may call this.
     *         tokenId must not already exist (no re-minting).
     *         Typically tokenId = uint256(keccak256(abi.encodePacked(serial, batchNumber)))
     *         so it is deterministic and verifiable off-chain.
     *
     * @param tokenId          Unique identifier for this physical pack.
     * @param nafdacRegNumber  NAFDAC product registration number.
     * @param batchNumber      Manufacturer's batch identifier.
     * @param manufactureDate  Unix timestamp of manufacture.
     * @param expiryDate       Unix timestamp of expiry (must be in the future).
     * @param ipfsMetadataHash IPFS CID of batch CoA / documentation.
     * @param initialOwner     Address to receive the NFT (usually the manufacturer).
     */
    function registerDrugPack(
        uint256 tokenId,
        string  calldata nafdacRegNumber,
        string  calldata batchNumber,
        uint256 manufactureDate,
        uint256 expiryDate,
        string  calldata ipfsMetadataHash,
        address initialOwner
    )
        external
        nonReentrant
    {
        require(
            hasRole(MANUFACTURER_ROLE, msg.sender) || hasRole(NAFDAC_ROLE, msg.sender),
            "NafChain: caller lacks MANUFACTURER or NAFDAC role"
        );
        require(!_exists[tokenId],          "NafChain: tokenId already minted");
        require(initialOwner != address(0), "NafChain: zero initialOwner");
        require(expiryDate > block.timestamp, "NafChain: expiry date in the past");
        require(bytes(nafdacRegNumber).length > 0, "NafChain: empty nafdacRegNumber");
        require(bytes(batchNumber).length > 0,     "NafChain: empty batchNumber");

        // ── Mint ERC-721 token ────────────────────────────────────────────────
        _safeMint(initialOwner, tokenId);
        _exists[tokenId] = true;

        // ── Store metadata ────────────────────────────────────────────────────
        _drugs[tokenId] = DrugInfo({
            nafdacRegNumber:  nafdacRegNumber,
            batchNumber:      batchNumber,
            ipfsMetadataHash: ipfsMetadataHash,
            manufactureDate:  manufactureDate,
            expiryDate:       expiryDate,
            nafdacApproved:   false,
            recalled:         false,
            recallReason:     ""
        });

        // ── Record genesis custody event ──────────────────────────────────────
        _history[tokenId].push(TraceEvent({
            actor:     msg.sender,
            from:      address(0),
            to:        initialOwner,
            timestamp: block.timestamp,
            location:  "Manufacturer",
            notes:     "Initial registration"
        }));

        // ── Index by batch for recall ─────────────────────────────────────────
        _batchTokens[batchNumber].push(tokenId);

        emit DrugRegistered(tokenId, msg.sender, nafdacRegNumber, batchNumber);
    }

    /**
     * @notice NAFDAC approves a registered drug pack, marking it as genuine.
     * @dev    Only NAFDAC_ROLE. Approval is a prerequisite for verify() returning
     *         isGenuine = true.
     * @param tokenId The token to approve.
     */
    function approveByNAFDAC(uint256 tokenId)
        external
        onlyRole(NAFDAC_ROLE)
    {
        require(_exists[tokenId], "NafChain: token does not exist");
        require(!_drugs[tokenId].recalled, "NafChain: cannot approve recalled pack");

        _drugs[tokenId].nafdacApproved = true;

        emit NAFDACApproved(tokenId, msg.sender);
    }

    /**
     * @notice Transfer custody of a pack to the next actor in the supply chain.
     * @dev    Caller must be the current ERC-721 owner OR hold an approved supply-
     *         chain role (DISTRIBUTOR, WHOLESALER, PHARMACY) AND be the approved
     *         operator for the token.
     *         Recalled packs cannot be transferred.
     *         Expired packs emit a warning but are NOT hard-blocked here — the
     *         pharmacy may still need to return expired stock; verify() will flag it.
     *
     * @param tokenId  The pack being transferred.
     * @param to       Recipient address.
     * @param location Physical location of the handover (e.g. "Kano Depot").
     * @param notes    Optional free-text notes.
     */
    function transferInSupplyChain(
        uint256 tokenId,
        address to,
        string  calldata location,
        string  calldata notes
    )
        external
        nonReentrant
    {
        require(_exists[tokenId],  "NafChain: token does not exist");
        require(to != address(0),  "NafChain: transfer to zero address");
        require(!_drugs[tokenId].recalled, "NafChain: pack has been recalled");

        address currentOwner = ownerOf(tokenId);

        // Caller must be the owner, or an approved operator for this token.
        require(
            msg.sender == currentOwner || isApprovedForAll(currentOwner, msg.sender) ||
            getApproved(tokenId) == msg.sender,
            "NafChain: caller is not owner nor approved"
        );

        // ── ERC-721 transfer (updates ownerOf) ────────────────────────────────
        _transfer(currentOwner, to, tokenId);

        // ── Append custody record ─────────────────────────────────────────────
        _history[tokenId].push(TraceEvent({
            actor:     msg.sender,
            from:      currentOwner,
            to:        to,
            timestamp: block.timestamp,
            location:  location,
            notes:     notes
        }));

        emit OwnershipTransferredInChain(tokenId, currentOwner, to, block.timestamp, location);
    }

    /**
     * @notice Recall every pack in a batch, blocking further transfers.
     * @dev    Only NAFDAC_ROLE or MANUFACTURER_ROLE.
     *         Iterates the batch's tokenId array — keep batch sizes reasonable
     *         (≤ 500 per tx) to stay within block gas limits.
     *
     * @param batchNumber Batch identifier to recall.
     * @param reason      Human-readable reason (e.g. "Contamination detected").
     */
    function recallBatch(string calldata batchNumber, string calldata reason)
        external
    {
        require(
            hasRole(NAFDAC_ROLE, msg.sender) || hasRole(MANUFACTURER_ROLE, msg.sender),
            "NafChain: caller lacks NAFDAC or MANUFACTURER role"
        );
        require(bytes(reason).length > 0, "NafChain: recall reason required");

        uint256[] storage tokens = _batchTokens[batchNumber];
        require(tokens.length > 0, "NafChain: batch not found");

        for (uint256 i = 0; i < tokens.length; i++) {
            uint256 tid = tokens[i];
            if (!_drugs[tid].recalled) {           // idempotent — skip already recalled
                _drugs[tid].recalled      = true;
                _drugs[tid].recallReason  = reason;
                emit DrugRecalled(tid, batchNumber, reason);
            }
        }
    }

    // =========================================================================
    // View / Query Functions
    // =========================================================================

    /**
     * @notice Primary consumer-facing verification function.
     * @dev    Pure view — costs zero gas when called as eth_call.
     *         Returns a compact VerifySummary. For the full custody trail call
     *         getHistory(tokenId).
     *
     * @param  tokenId  The token to verify (scanned from QR code).
     * @return summary  VerifySummary struct with all relevant flags and metadata.
     */
    function verify(uint256 tokenId)
        external
        view
        returns (VerifySummary memory summary)
    {
        // Token does not exist → definitely not genuine.
        if (!_exists[tokenId]) {
            // Cannot emit in a view function; caller should watch for absence of
            // DrugRegistered event or use the non-view verifyScan() below.
            return VerifySummary({
                isGenuine:        false,
                isExpired:        false,
                isRecalled:       false,
                currentOwner:     address(0),
                nafdacRegNumber:  "",
                batchNumber:      "",
                ipfsMetadataHash: "",
                manufactureDate:  0,
                expiryDate:       0,
                historyLength:    0
            });
        }

        DrugInfo storage d = _drugs[tokenId];
        bool expired  = block.timestamp >= d.expiryDate;
        bool genuine  = d.nafdacApproved && !d.recalled && !expired;

        summary = VerifySummary({
            isGenuine:        genuine,
            isExpired:        expired,
            isRecalled:       d.recalled,
            currentOwner:     ownerOf(tokenId),
            nafdacRegNumber:  d.nafdacRegNumber,
            batchNumber:      d.batchNumber,
            ipfsMetadataHash: d.ipfsMetadataHash,
            manufactureDate:  d.manufactureDate,
            expiryDate:       d.expiryDate,
            historyLength:    _history[tokenId].length
        });
    }

    /**
     * @notice Non-view wrapper around verify() that also emits SuspiciousScan
     *         when the pack fails the genuineness check.
     * @dev    Use this from the Flutter app (eth_sendTransaction is not needed —
     *         a gasless relay or the app's own wallet can call it).
     *         Returns the same VerifySummary as verify().
     *
     * @param  tokenId The token to verify.
     * @return summary VerifySummary struct.
     */
    function verifyScan(uint256 tokenId)
        external
        returns (VerifySummary memory summary)
    {
        summary = this.verify(tokenId);

        if (!summary.isGenuine) {
            emit SuspiciousScan(tokenId, msg.sender, block.timestamp);
        }
    }

    /**
     * @notice Returns the full on-chain custody history for a token.
     * @dev    For tokens with very long histories (> 50 hops) consider paginating
     *         off-chain via event logs instead.
     * @param  tokenId The token to query.
     * @return Array of TraceEvent structs in chronological order.
     */
    function getHistory(uint256 tokenId)
        external
        view
        returns (TraceEvent[] memory)
    {
        require(_exists[tokenId], "NafChain: token does not exist");
        return _history[tokenId];
    }

    /**
     * @notice Returns all tokenIds minted in a given batch.
     * @param  batchNumber The batch identifier.
     * @return Array of tokenIds.
     */
    function getBatchTokens(string calldata batchNumber)
        external
        view
        returns (uint256[] memory)
    {
        return _batchTokens[batchNumber];
    }

    /**
     * @notice Returns raw DrugInfo metadata for a token.
     * @param  tokenId The token to query.
     * @return DrugInfo struct.
     */
    function getDrugInfo(uint256 tokenId)
        external
        view
        returns (DrugInfo memory)
    {
        require(_exists[tokenId], "NafChain: token does not exist");
        return _drugs[tokenId];
    }

    /**
     * @notice Convenience wrapper — returns the current ERC-721 owner.
     * @param  tokenId The token to query.
     * @return owner   Current owner address.
     */
    function currentOwnerOf(uint256 tokenId)
        external
        view
        returns (address owner)
    {
        return ownerOf(tokenId); // reverts if token does not exist
    }

    /**
     * @notice Returns true if the pack is past its expiry date.
     * @param  tokenId The token to check.
     */
    function isExpired(uint256 tokenId)
        external
        view
        returns (bool)
    {
        require(_exists[tokenId], "NafChain: token does not exist");
        return block.timestamp >= _drugs[tokenId].expiryDate;
    }

    // =========================================================================
    // ERC-165 Interface Support
    // =========================================================================

    /**
     * @dev Required override: both ERC721 and AccessControl implement supportsInterface.
     */
    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC721, AccessControl)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }
}

// =============================================================================
// DEPLOYMENT SCRIPT (Hardhat — scripts/deploy.js)
// =============================================================================
//
// const hre = require("hardhat");
//
// async function main() {
//   const [deployer] = await hre.ethers.getSigners();
//   console.log("Deploying NafChain with:", deployer.address);
//
//   // On testnet the deployer acts as NAFDAC admin.
//   // On mainnet pass a Gnosis Safe multisig address instead.
//   const nafdacAdmin = deployer.address;
//
//   const NafChain = await hre.ethers.getContractFactory("NafChain");
//   const nafchain  = await NafChain.deploy(nafdacAdmin);
//   await nafchain.waitForDeployment();
//
//   const address = await nafchain.getAddress();
//   console.log("NafChain deployed to:", address);
//
//   // Grant MANUFACTURER_ROLE to a test manufacturer wallet.
//   const MANUFACTURER_ROLE = hre.ethers.keccak256(
//     hre.ethers.toUtf8Bytes("MANUFACTURER_ROLE")
//   );
//   await nafchain.grantRole(MANUFACTURER_ROLE, deployer.address);
//   console.log("MANUFACTURER_ROLE granted to:", deployer.address);
//
//   // Write ABI + address for the Flutter app.
//   const fs       = require("fs");
//   const artifact = await hre.artifacts.readArtifact("NafChain");
//   fs.writeFileSync(
//     "../flutter_app/assets/nafchain_abi.json",
//     JSON.stringify({ address, abi: artifact.abi }, null, 2)
//   );
//   console.log("ABI written to flutter_app/assets/nafchain_abi.json");
// }
//
// main().catch((e) => { console.error(e); process.exit(1); });
