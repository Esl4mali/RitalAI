#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [[ $# -lt 1 ]]; then
  echo "Usage: ./scripts/release.sh <new-version> [\"Release notes\"]" >&2
  echo "Example: ./scripts/release.sh 1.1.0 \"تحسينات في السرعة والمظهر\"" >&2
  exit 1
fi

NEW_VERSION="${1#v}"
NOTES="${2:-RitalAI v${NEW_VERSION} — macOS Universal (.dmg) & Windows Tauri v2 (.exe/.msi)}"
TAG="v${NEW_VERSION}"

if ! [[ "$NEW_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-.][A-Za-z0-9.]+)?$ ]]; then
  echo "Error: Invalid semver version: $NEW_VERSION" >&2
  exit 1
fi

echo "1. Updating version files to ${NEW_VERSION}..."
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

tauri_conf = root / "windows" / "src-tauri" / "tauri.conf.json"
if tauri_conf.exists():
    data = json.loads(tauri_conf.read_text(encoding="utf-8"))
    data["version"] = ver
    tauri_conf.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

cargo_toml = root / "windows" / "src-tauri" / "Cargo.toml"
if cargo_toml.exists():
    text = cargo_toml.read_text(encoding="utf-8")
    text = re.sub(r'(?m)^version = "[^"]+"', f'version = "{ver}"', text, count=1)
    cargo_toml.write_text(text, encoding="utf-8")
PY

echo "2. Building macOS Universal app and DMG..."
"$ROOT_DIR/scripts/build_dmg.sh"

echo "3. Regenerating screenshots..."
"$ROOT_DIR/build/RitalAI.app/Contents/MacOS/RitalAI" --export-screenshots "$ROOT_DIR/docs/screenshots"

echo "4. Committing version bump and tagging ${TAG}..."
git add -A
git commit -m "chore(release): ${TAG} — ${NOTES}"
git tag -a "$TAG" -m "RitalAI ${TAG}"

if git remote get-url origin >/dev/null 2>&1; then
  git push origin main
  git push origin "$TAG"
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    DMG_PATH="$ROOT_DIR/build/RitalAI-${NEW_VERSION}.dmg"
    echo "5. Creating GitHub Release ${TAG}..."
    gh release create "$TAG" "$DMG_PATH" \
      --title "RitalAI ${TAG} — للترجمة" \
      --notes "$NOTES"
    echo "Release ${TAG} published! GitHub Actions will attach the Windows installer automatically."
  else
    echo "Warning: gh CLI not authenticated. Tag pushed; authenticate with 'gh auth login' to attach assets."
  fi
else
  echo "No 'origin' remote configured yet. Run './scripts/publish_github.sh' after 'gh auth login'."
fi
