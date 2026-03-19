# NafChain — Pharmaceutical Verification on Polygon

> Scan a QR code → **GENUINE** or **FAKE** in under 3 seconds. Built for Nigeria.

---

## Project Structure

```
naf/
├── contracts/          # Solidity smart contracts (Hardhat)
│   ├── contracts/NafChain.sol
│   ├── scripts/deploy.js
│   ├── scripts/seed_testdata.js
│   └── test/NafChain.test.js
├── flutter_app/        # Flutter mobile app (Android + iOS)
│   ├── lib/
│   │   ├── main.dart
│   │   ├── core/           # blockchain_service, router
│   │   ├── features/
│   │   │   ├── auth/       # role_select_screen
│   │   │   ├── verify/     # scan_screen, result_screen
│   │   │   ├── supply_chain/
│   │   │   ├── manufacturer/
│   │   │   └── admin/
│   │   └── shared/         # theme, utils/strings
│   └── pubspec.yaml
├── backend/
│   └── functions/      # Firebase Cloud Functions (Node.js)
│       └── index.js
├── qr_generator/
│   └── generate_qr.py  # Bulk QR generation script
└── README.md
```

---

## 1. Run Locally (Polygon Mumbai Testnet)

### Prerequisites
- Node.js 20+, Flutter 3.24+, Python 3.10+
- MetaMask with Mumbai testnet MATIC (free from [faucet.polygon.technology](https://faucet.polygon.technology))
- Firebase project (free tier)

### Smart Contracts

```bash
cd contracts
cp .env.example .env
# Fill in DEPLOYER_PRIVATE_KEY, MUMBAI_RPC_URL, POLYGONSCAN_API_KEY

npm install
npm run compile
npm run test                    # Run all tests
npm run deploy:mumbai           # Deploy to Mumbai
```

After deploy, `flutter_app/assets/nafchain_abi.json` is auto-generated.

### Seed Test Data

```bash
cd contracts
node scripts/seed_testdata.js
# Creates 5 Nigerian drug batches (Panadol, Augmentin, Coartem, Lonart, Amoxicillin)
# Saves token IDs to test_token_ids.json
```

### Flutter App

```bash
cd flutter_app
flutter pub get
flutter run                     # Android/iOS device or emulator
```

### Firebase Functions

```bash
cd backend/functions
npm install
firebase login
firebase use --add              # Select your project

firebase functions:config:set \
  nafchain.rpc_url="https://rpc-mumbai.maticvigil.com" \
  nafchain.private_key="YOUR_RELAY_WALLET_PRIVATE_KEY" \
  nafchain.contract="YOUR_CONTRACT_ADDRESS" \
  infura.project_id="YOUR_INFURA_ID" \
  infura.secret="YOUR_INFURA_SECRET"

firebase deploy --only functions
```

### QR Generator

```bash
cd qr_generator
pip install "qrcode[pil]" pycryptodome reportlab pillow
python generate_qr.py \
  --batch BATCH-PAN-2024-001 \
  --drug "Panadol Extra 500mg" \
  --count 10000 \
  --out ./output \
  --pdf
```

---

## 2. Deploy to Mainnet (Polygon)

```bash
cd contracts
# Update .env: POLYGON_RPC_URL, DEPLOYER_PRIVATE_KEY (mainnet wallet)
npm run deploy:mainnet

# Verify on Polygonscan
npx hardhat verify --network polygon <CONTRACT_ADDRESS> <NAFDAC_ADMIN_ADDRESS>
```

**Mainnet checklist:**
- [ ] Use a hardware wallet or multisig (Gnosis Safe) for `DEFAULT_ADMIN_ROLE`
- [ ] Use a separate multisig for `NAFDAC_ROLE`
- [ ] Audit the contract before mainnet (recommend Certik or OpenZeppelin)
- [ ] Set up Polygon gas station for gasless consumer verification

---

## 3. Cost Per Pack on Polygon

| Operation | Gas (est.) | Cost at 30 gwei | Cost in ₦ (MATIC ≈ ₦1,200) |
|-----------|-----------|-----------------|------------------------------|
| registerBatch (per pack) | ~45,000 | ~0.00135 MATIC | **≈ ₦1.62** |
| transferPack | ~35,000 | ~0.00105 MATIC | **≈ ₦1.26** |
| verify (read-only call) | 0 | **FREE** | **₦0** |
| Consumer QR scan | 0 | **FREE** | **₦0** |

> **Consumer verification is always free** — it's a read-only `eth_call`.  
> Total cost per pack lifecycle (register + 3 transfers): **≈ ₦6.66**  
> At scale with Polygon's gas optimizations: **< ₦2 per verification** ✓

---

## 4. Switch to Hyperledger Fabric

For a fully permissioned network (e.g. NAFDAC runs their own nodes):

1. **Chaincode** — Port `NafChain.sol` logic to Node.js chaincode:
   ```
   contracts/fabric-chaincode/nafchain.js  (TODO — see fabric branch)
   ```
2. **Network** — Use `fabric-samples/test-network` for local dev
3. **Flutter** — Replace `web3dart` calls in `blockchain_service.dart` with HTTP calls to a Fabric REST gateway (`fabric-gateway` SDK)
4. **Trade-offs:**
   - ✅ No gas fees, faster finality, fully private
   - ❌ Requires running validator nodes (higher infra cost)
   - ❌ Less transparent to consumers (no public explorer)

**Recommendation:** Start with Polygon (public, cheap, mobile-friendly). Add Fabric as a private enterprise layer for B2B transfers if NAFDAC requires it.

---

## 5. Test QR Codes (Nigerian Drugs)

After running `seed_testdata.js`, scan these token IDs in the app:

| Drug | Batch | Expected Result |
|------|-------|-----------------|
| Panadol Extra 500mg | BATCH-PAN-2024-001 | ✅ GENUINE |
| Augmentin 625mg | BATCH-AUG-2024-001 | ✅ GENUINE |
| Coartem 80/480mg | BATCH-COA-2024-001 | ✅ GENUINE |
| `999999999` (random) | — | ❌ FAKE |

Token IDs are in `contracts/test_token_ids.json` after seeding.

---

## Architecture

```
Consumer Phone
    │ scan QR (tokenId)
    ▼
Flutter App
    │ eth_call verify(tokenId)  [free, <1s on Polygon]
    ▼
Polygon RPC (Mumbai/Mainnet)
    │
    ▼
NafChain.sol
    │ returns (genuine, packInfo, history)
    ▼
Flutter Result Screen
    │ cache in SharedPreferences (offline support)
    │
    ├── GENUINE → green screen + journey timeline
    └── FAKE    → red screen + WhatsApp NAFDAC report
```

---

## NAFDAC WhatsApp Report

The "Report to NAFDAC" button opens:
```
https://wa.me/2348001623322?text=Suspicious+medicine+tokenId:+<ID>
```
Replace `2348001623322` with the official NAFDAC WhatsApp number when available.

---

## Environment Variables

```bash
# contracts/.env
DEPLOYER_PRIVATE_KEY=0x...
MUMBAI_RPC_URL=https://rpc-mumbai.maticvigil.com
POLYGON_RPC_URL=https://polygon-rpc.com
POLYGONSCAN_API_KEY=...
```
