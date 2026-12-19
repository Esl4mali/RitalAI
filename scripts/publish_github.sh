#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="1.0.0"
if [[ -f "$ROOT_DIR/VERSION" ]]; then
  VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
fi
TAG="v${VERSION}"
REPO_NAME="${1:-RitalAI}"

if ! command -v gh >/dev/null 2>&1; then
  echo "Error: GitHub CLI (gh) is not installed. Install via: brew install gh" >&2
  exit 1
fi

if ! gh auth status >/dev/null 2>&1; then
  cat >&2 <<'MSG'
لم يتم تسجيل الدخول إلى GitHub بعد.
يرجى تنفيذ الأمر التالي مرة واحدة ثم إعادة تشغيل هذا السكربت:

  gh auth login
  ./scripts/publish_github.sh

Not logged into GitHub yet. Run 'gh auth login' once, then re-run './scripts/publish_github.sh'.
MSG
  exit 1
fi

# Configure git author from GitHub profile if not set
if [[ -z "$(git config user.name || true)" ]]; then
  GH_NAME="$(gh api user -q '.name // .login')"
  git config user.name "$GH_NAME"
fi
if [[ -z "$(git config user.email || true)" ]]; then
  GH_LOGIN="$(gh api user -q '.login')"
  GH_ID="$(gh api user -q '.id')"
  git config user.email "${GH_ID}+${GH_LOGIN}@users.noreply.github.com"
fi

if ! git remote get-url origin >/dev/null 2>&1; then
  echo "Creating public GitHub repository '${REPO_NAME}'..."
  gh repo create "$REPO_NAME" \
    --public \
    --source=. \
    --remote=origin \
    --description "RitalAI — للترجمة الذكية وأدوات الكتابة | Smart Translation & AI Desktop Assistant (macOS & Windows)"
fi

# Update README download badge to point to the real repo URL
GH_REPO_FULL="$(gh repo view --json nameWithOwner -q '.nameWithOwner' || true)"
if [[ -n "$GH_REPO_FULL" ]]; then
  if grep -q "OWNER/RitalAI" "$ROOT_DIR/README.md"; then
    python3 -c '
import pathlib, sys
p = pathlib.Path(sys.argv[1])
p.write_text(p.read_text(encoding="utf-8").replace("OWNER/RitalAI", sys.argv[2]), encoding="utf-8")
' "$ROOT_DIR/README.md" "$GH_REPO_FULL"
    git add README.md
    git diff --cached --quiet || git commit -m "docs: link download badge to ${GH_REPO_FULL}"
  fi
fi

echo "Pushing main and tag ${TAG}..."
git push -u origin main
git rev-parse "$TAG" >/dev/null 2>&1 || git tag -a "$TAG" -m "RitalAI ${TAG}"
git push origin "$TAG"

DMG_PATH="$ROOT_DIR/build/RitalAI-${VERSION}.dmg"
if [[ -f "$DMG_PATH" ]]; then
  echo "Publishing GitHub Release ${TAG} with ${DMG_PATH}..."
  if gh release view "$TAG" >/dev/null 2>&1; then
    gh release upload "$TAG" "$DMG_PATH" --clobber
  else
    gh release create "$TAG" "$DMG_PATH" \
      --title "RitalAI ${TAG} — للترجمة الذكية" \
      --notes "أول إصدار رسمي من RitalAI — للترجمة الذكية وأدوات الكتابة (macOS Universal DMG + Windows Tauri v2 يُبنى تلقائياً عبر GitHub Actions)."
  fi
fi

echo "Published successfully! Repository: https://github.com/${GH_REPO_FULL:-$REPO_NAME}"
