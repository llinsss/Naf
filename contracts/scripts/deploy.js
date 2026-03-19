const hre = require("hardhat");

async function main() {
  const [deployer] = await hre.ethers.getSigners();
  console.log("Deploying NafChain with:", deployer.address);

  // On testnet the deployer acts as NAFDAC admin.
  // On mainnet pass a Gnosis Safe multisig address instead.
  const nafdacAdmin = deployer.address;

  const NafChain = await hre.ethers.getContractFactory("NafChain");
  const nafchain  = await NafChain.deploy(nafdacAdmin);
  await nafchain.waitForDeployment();

  const address = await nafchain.getAddress();
  console.log("NafChain deployed to:", address);

  // Grant MANUFACTURER_ROLE to deployer for testnet convenience.
  // On mainnet grant this only to verified manufacturer wallets.
  const MANUFACTURER_ROLE = hre.ethers.keccak256(
    hre.ethers.toUtf8Bytes("MANUFACTURER_ROLE")
  );
  await nafchain.grantRole(MANUFACTURER_ROLE, deployer.address);
  console.log("MANUFACTURER_ROLE granted to deployer (testnet only)");

  // Write ABI + address for the Flutter app.
  const fs       = require("fs");
  const artifact = await hre.artifacts.readArtifact("NafChain");
  fs.writeFileSync(
    "../flutter_app/assets/nafchain_abi.json",
    JSON.stringify({ address, abi: artifact.abi }, null, 2)
  );
  console.log("ABI written to flutter_app/assets/nafchain_abi.json");
}

main().catch((e) => { console.error(e); process.exit(1); });
