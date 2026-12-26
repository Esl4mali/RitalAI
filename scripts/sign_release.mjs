// Signs release installer assets (.dmg, .exe, .msi) by signing each file's 32-byte
// raw SHA-256 digest with Ed25519 and immediately verifying the resulting <asset>.sig
// against the pinned public key embedded below.
//
// Environment:
//   RITALAI_ED25519_PRIVATE_KEY  PKCS#8 PEM or base64-encoded PKCS#8 DER private key.
//                                When unset, warns and skips .sig generation unless
//                                --require-key is passed.
//
// Usage:
//   node scripts/sign_release.mjs [--require-key] [--verify] <asset1> [<asset2> ...]

import crypto from "node:crypto";
import fs from "node:fs";
import fsp from "node:fs/promises";
import path from "node:path";
import { pathToFileURL } from "node:url";

export const PINNED_ED25519_PUBLIC_KEY_B64 = "/9Wgu0YVr+XQe81uDoHt8ou9AOfqbg0o6P30kTMNb4k=";

const ED25519_SPKI_PREFIX = Buffer.from("302a300506032b6570032100", "hex");
const MAX_SIG_FILE_BYTES = 4096;

export function getPinnedPublicKey() {
  const raw = Buffer.from(PINNED_ED25519_PUBLIC_KEY_B64, "base64");
  if (raw.length !== 32) {
    throw new Error(`Invalid pinned Ed25519 public key length: ${raw.length}`);
  }
  return crypto.createPublicKey({
    key: Buffer.concat([ED25519_SPKI_PREFIX, raw]),
    format: "der",
    type: "spki",
  });
}

export function loadPrivateKey(rawInput) {
  const trimmed = rawInput.trim();
  let keyObj;
  if (trimmed.startsWith("-----BEGIN")) {
    const normalizedPem = trimmed.includes("\n")
      ? trimmed
      : trimmed.replace(/\\n/g, "\n");
    keyObj = crypto.createPrivateKey({
      key: normalizedPem,
      format: "pem",
      type: "pkcs8",
    });
  } else {
    const der = Buffer.from(trimmed.replace(/\s+/g, ""), "base64");
    keyObj = crypto.createPrivateKey({
      key: der,
      format: "der",
      type: "pkcs8",
    });
  }

  if (keyObj.asymmetricKeyType !== "ed25519") {
    throw new Error(`Expected ed25519 private key, got ${keyObj.asymmetricKeyType}`);
  }

  // Ensure the supplied private key corresponds to the pinned public key.
  const derivedSpki = crypto.createPublicKey(keyObj).export({ format: "der", type: "spki" });
  const derivedRawB64 = derivedSpki.subarray(-32).toString("base64");
  if (derivedRawB64 !== PINNED_ED25519_PUBLIC_KEY_B64) {
    throw new Error(
      "RITALAI_ED25519_PRIVATE_KEY does not match PINNED_ED25519_PUBLIC_KEY_B64"
    );
  }
  return keyObj;
}

export async function sha256DigestFile(filePath) {
  const hash = crypto.createHash("sha256");
  await new Promise((resolve, reject) => {
    const stream = fs.createReadStream(filePath);
    stream.on("data", (chunk) => hash.update(chunk));
    stream.on("error", reject);
    stream.on("end", resolve);
  });
  return hash.digest();
}

export async function verifyAssetSignature(assetPath, sigPath = `${assetPath}.sig`) {
  const stat = await fsp.stat(sigPath);
  if (!stat.isFile() || stat.size === 0 || stat.size > MAX_SIG_FILE_BYTES) {
    throw new Error(`Invalid signature file size for ${sigPath}: ${stat.size}`);
  }
  const sigText = (await fsp.readFile(sigPath, "utf8")).trim();
  const sigBytes = Buffer.from(sigText, "base64");
  if (sigBytes.length !== 64) {
    throw new Error(`Invalid Ed25519 signature byte length in ${sigPath}: ${sigBytes.length}`);
  }
  const digest = await sha256DigestFile(assetPath);
  const pubKey = getPinnedPublicKey();
  const ok = crypto.verify(null, digest, pubKey, sigBytes);
  if (!ok) {
    throw new Error(`Ed25519 signature verification failed for ${assetPath}`);
  }
  return { digestHex: digest.toString("hex"), sigB64: sigText };
}

export async function signAsset(assetPath, privateKey) {
  const stat = await fsp.stat(assetPath);
  if (!stat.isFile()) {
    throw new Error(`Not a regular file: ${assetPath}`);
  }

  const digest = await sha256DigestFile(assetPath);
  const sigBytes = crypto.sign(null, digest, privateKey);
  if (sigBytes.length !== 64) {
    throw new Error(`Unexpected Ed25519 signature length: ${sigBytes.length}`);
  }
  const sigB64 = sigBytes.toString("base64");
  const sigPath = `${assetPath}.sig`;
  await fsp.writeFile(sigPath, `${sigB64}\n`, "utf8");

  try {
    await verifyAssetSignature(assetPath, sigPath);
  } catch (err) {
    await fsp.rm(sigPath, { force: true });
    throw err;
  }

  return { assetPath, sigPath, digestHex: digest.toString("hex") };
}

async function main(argv) {
  let requireKey = false;
  let verifyOnly = false;
  const targets = [];

  for (const arg of argv) {
    if (arg === "--require-key") {
      requireKey = true;
    } else if (arg === "--verify") {
      verifyOnly = true;
    } else if (arg === "-h" || arg === "--help") {
      console.log("Usage: node scripts/sign_release.mjs [--require-key] [--verify] <asset>...");
      return 0;
    } else {
      targets.push(arg);
    }
  }

  if (targets.length === 0) {
    console.error("Error: at least one release asset path is required.");
    return 1;
  }

  if (verifyOnly) {
    for (const asset of targets) {
      const { digestHex } = await verifyAssetSignature(asset);
      console.log(`Verified ${path.basename(asset)}.sig (sha256:${digestHex})`);
    }
    return 0;
  }

  const rawKey = (process.env.RITALAI_ED25519_PRIVATE_KEY ?? "").trim();
  if (!rawKey) {
    const msg =
      "WARNING: RITALAI_ED25519_PRIVATE_KEY is unset; skipping Ed25519 .sig generation.";
    if (requireKey) {
      console.error(`ERROR: ${msg}`);
      return 1;
    }
    console.warn(msg);
    return 0;
  }

  const privateKey = loadPrivateKey(rawKey);
  for (const asset of targets) {
    const { sigPath, digestHex } = await signAsset(asset, privateKey);
    console.log(
      `Signed & verified ${path.basename(asset)} -> ${path.basename(sigPath)} (sha256:${digestHex})`
    );
  }
  return 0;
}

const isEntrypoint =
  process.argv[1] &&
  import.meta.url === pathToFileURL(fs.realpathSync(process.argv[1])).href;

if (isEntrypoint) {
  main(process.argv.slice(2))
    .then((code) => {
      process.exitCode = code;
    })
    .catch((err) => {
      console.error(`Error: ${err instanceof Error ? err.message : String(err)}`);
      process.exitCode = 1;
    });
}
