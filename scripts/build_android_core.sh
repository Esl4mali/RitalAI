#!/usr/bin/env bash
# Builds crates/ritalai-core for the Android app: device libraries, a host library for the JVM
# unit tests and the Kotlin bindings. Needs cargo-ndk, the two Android Rust targets and an NDK.
# Run before Gradle. Output: android/app/build/rustcore/
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT_DIR/android/app/build/rustcore"
cd "$ROOT_DIR/crates/ritalai-core"
rm -rf "$OUT"
mkdir -p "$OUT/host"

# 16 KB pages, required on newer devices.
RUSTFLAGS="-C link-arg=-Wl,-z,max-page-size=16384" \
  cargo ndk --platform 29 -t arm64-v8a -t armeabi-v7a -o "$OUT/jniLibs" build --release --locked --features ffi

cargo build --locked --features ffi
cp target/debug/libritalai_core.so "$OUT/host/"
cargo run --locked --features bindgen --bin uniffi-bindgen -- \
  generate "$OUT/host/libritalai_core.so" --language kotlin --out-dir "$OUT/kotlin" --no-format
