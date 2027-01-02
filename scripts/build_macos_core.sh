#!/usr/bin/env bash
# Builds crates/ritalai-core for the macOS app: a universal static library as an XCFramework and
# the Swift bindings. Needs Xcode and rustup. Run before `swift build`; the output is not in git.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT_DIR/crates/ritalai-core/target/macos"
TARGETS=(aarch64-apple-darwin x86_64-apple-darwin)
export MACOSX_DEPLOYMENT_TARGET=14.0
cd "$ROOT_DIR/crates/ritalai-core"
rm -rf "$OUT" "$ROOT_DIR/Frameworks/ritalai_coreFFI.xcframework"
mkdir -p "$OUT/headers" "$OUT/swift" "$ROOT_DIR/Frameworks" "$ROOT_DIR/Sources/RitalAIRustCore"

rustup target add "${TARGETS[@]}"
libs=()
for target in "${TARGETS[@]}"; do
  cargo rustc --release --locked --features ffi --target "$target" --lib --crate-type staticlib
  libs+=("target/$target/release/libritalai_core.a")
done
lipo -create "${libs[@]}" -output "$OUT/libritalai_core.a"

cargo build --locked --features ffi
cargo run --locked --features bindgen --bin uniffi-bindgen -- \
  generate target/debug/libritalai_core.dylib --language swift --out-dir "$OUT/swift" --no-format

cp "$OUT/swift/ritalai_coreFFI.h" "$OUT/headers/"
cp "$OUT/swift/ritalai_coreFFI.modulemap" "$OUT/headers/module.modulemap"
xcodebuild -create-xcframework -library "$OUT/libritalai_core.a" -headers "$OUT/headers" \
  -output "$ROOT_DIR/Frameworks/ritalai_coreFFI.xcframework"
cp "$OUT/swift/ritalai_core.swift" "$ROOT_DIR/Sources/RitalAIRustCore/"
