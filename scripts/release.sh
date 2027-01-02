#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [[ $# -lt 1 ]]; then
  echo "Usage: ./scripts/release.sh <new-version> [\"Release notes\"]" >&2
  echo "Example: ./scripts/release.sh 1.3.0 \"تحديثات الأمان والأداء\"" >&2
  exit 1
fi

NEW_VERSION="${1#v}"
NOTES="${2:-RitalAI v${NEW_VERSION} — macOS Universal (.dmg), Windows Tauri v2 (.exe/.msi) & Android (.apk)}"
TAG="v${NEW_VERSION}"

if ! [[ "$NEW_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-.][A-Za-z0-9.]+)?$ ]]; then
  echo "Error: Invalid semver version: $NEW_VERSION" >&2
  exit 1
fi

if git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null; then
  echo "Error: Tag ${TAG} already exists locally." >&2
  exit 1
fi

echo "1. Updating version files and README links to ${NEW_VERSION}..."
printf "%s\n" "$NEW_VERSION" > "$ROOT_DIR/VERSION"

python3 - "$ROOT_DIR" "$NEW_VERSION" <<'PY'
import json, pathlib, re, sys

root = pathlib.Path(sys.argv[1])
ver = sys.argv[2]

pkg = root / "windows" / "package.json"
if pkg.exists():
    data = json.loads(pkg.read_text(encoding="utf-8"))
    data["version"] = ver
    pkg.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

pkg_lock = root / "windows" / "package-lock.json"
if pkg_lock.exists():
    data = json.loads(pkg_lock.read_text(encoding="utf-8"))
    data["version"] = ver
    if isinstance(data.get("packages"), dict) and isinstance(data["packages"].get(""), dict):
        data["packages"][""]["version"] = ver
    pkg_lock.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

tauri_conf = root / "windows" / "src-tauri" / "tauri.conf.json"
if tauri_conf.exists():
    data = json.loads(tauri_conf.read_text(encoding="utf-8"))
    data["version"] = ver
    tauri_conf.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

for cargo_toml in (root / "windows" / "src-tauri" / "Cargo.toml", root / "crates" / "ritalai-core" / "Cargo.toml"):
    text = cargo_toml.read_text(encoding="utf-8")
    text = re.sub(r'(?m)^version = "[^"]+"', f'version = "{ver}"', text, count=1)
    cargo_toml.write_text(text, encoding="utf-8")

for cargo_lock in (root / "windows" / "src-tauri" / "Cargo.lock", root / "crates" / "ritalai-core" / "Cargo.lock"):
    lock_text = cargo_lock.read_text(encoding="utf-8")
    lock_text = re.sub(
        r'(?m)(^\[\[package\]\]\nname = "ritalai(?:-core)?"\nversion = )"[^"]+"',
        rf'\g<1>"{ver}"',
        lock_text,
    )
    cargo_lock.write_text(lock_text, encoding="utf-8")

for readme in (root / "README.md", root / "README.en.md"):
    if readme.exists():
        rd = readme.read_text(encoding="utf-8")
        rd = re.sub(r"/releases/download/v[0-9]+\.[0-9]+\.[0-9]+([-.][A-Za-z0-9.]+)?/", f"/releases/download/v{ver}/", rd)
        rd = re.sub(r"RitalAI-[0-9]+\.[0-9]+\.[0-9]+([-.][A-Za-z0-9.]+)?\.dmg", f"RitalAI-{ver}.dmg", rd)
        rd = re.sub(r"RitalAI_[0-9]+\.[0-9]+\.[0-9]+([-.][A-Za-z0-9.]+)?_x64-setup\.exe", f"RitalAI_{ver}_x64-setup.exe", rd)
        rd = re.sub(r"RitalAI_[0-9]+\.[0-9]+\.[0-9]+([-.][A-Za-z0-9.]+)?_x64_en-US\.msi", f"RitalAI_{ver}_x64_en-US.msi", rd)
        rd = re.sub(r"RitalAI-[0-9]+\.[0-9]+\.[0-9]+([-.][A-Za-z0-9.]+)?-arm64-v8a\.apk", f"RitalAI-{ver}-arm64-v8a.apk", rd)
        rd = re.sub(r"RitalAI-[0-9]+\.[0-9]+\.[0-9]+([-.][A-Za-z0-9.]+)?-armeabi-v7a\.apk", f"RitalAI-{ver}-armeabi-v7a.apk", rd)
        readme.write_text(rd, encoding="utf-8")
PY

echo "2. Staging versioned release files and creating tag ${TAG}..."
STAGE_FILES=(
  "VERSION"
  "windows/package.json"
  "windows/package-lock.json"
  "windows/src-tauri/tauri.conf.json"
  "windows/src-tauri/Cargo.toml"
  "crates/ritalai-core/Cargo.toml"
  "crates/ritalai-core/Cargo.lock"
  "README.md"
  "README.en.md"
)
if [[ -f "$ROOT_DIR/windows/src-tauri/Cargo.lock" ]]; then
  STAGE_FILES+=("windows/src-tauri/Cargo.lock")
fi

git add -- "${STAGE_FILES[@]}"
# Nothing to commit when the files are already at this version; still tag.
git diff --cached --quiet || git commit -m "chore(release): ${TAG} — ${NOTES}"
git tag -a "$TAG" -m "RitalAI ${TAG}"

if git remote get-url origin >/dev/null 2>&1; then
  echo "3. Pushing tag ${TAG} to origin (CI release workflow will build and publish assets)..."
  git push origin "$TAG"
  echo "Tag ${TAG} pushed. GitHub Actions will build, sign, and attach release assets."
  echo "Run 'git push origin HEAD' when ready to sync the release commit to your branch."
else
  echo "No 'origin' remote configured yet. Tag ${TAG} created locally."
fi
