// Fails when any version file differs from VERSION (and, on a tag build, when the tag does).
import fs from "node:fs";

const read = (p) => fs.readFileSync(new URL(`../${p}`, import.meta.url), "utf8");
const json = (p) => JSON.parse(read(p));
const version = read("VERSION").trim();
const lock = json("windows/package-lock.json");

const found = {
  "windows/package.json": json("windows/package.json").version,
  "windows/package-lock.json": lock.version,
  'windows/package-lock.json packages[""]': lock.packages?.[""]?.version,
  "windows/src-tauri/tauri.conf.json": json("windows/src-tauri/tauri.conf.json").version,
  "windows/src-tauri/Cargo.toml": read("windows/src-tauri/Cargo.toml").match(/^version = "([^"]+)"/m)?.[1],
  "windows/src-tauri/Cargo.lock": read("windows/src-tauri/Cargo.lock").match(/name = "ritalai"\r?\nversion = "([^"]+)"/)?.[1],
  "crates/ritalai-core/Cargo.toml": read("crates/ritalai-core/Cargo.toml").match(/^version = "([^"]+)"/m)?.[1],
  "crates/ritalai-core/Cargo.lock": read("crates/ritalai-core/Cargo.lock").match(/name = "ritalai-core"\r?\nversion = "([^"]+)"/)?.[1],
  "windows/src-tauri/Cargo.lock (ritalai-core)": read("windows/src-tauri/Cargo.lock").match(/name = "ritalai-core"\r?\nversion = "([^"]+)"/)?.[1],
};
if (process.env.GITHUB_REF_TYPE === "tag") {
  found["git tag"] = process.env.GITHUB_REF_NAME?.replace(/^v/, "");
}

const bad = Object.entries(found).filter(([, v]) => v !== version);
for (const [name, v] of bad) console.error(`::error::${name} is ${v}, VERSION is ${version}`);
if (bad.length) process.exit(1);
console.log(`All versions match ${version}`);
