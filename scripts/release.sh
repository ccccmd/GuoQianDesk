#!/usr/bin/env bash
set -euo pipefail

# 多版本一键发布脚本：
# 用法：bash scripts/release.sh 1.1.0 "本次版本更新说明"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

NEW_VERSION="${1:-}"
NOTES="${2:-详见 CHANGELOG.md}"

if [[ -z "$NEW_VERSION" ]]; then
  echo "用法: bash scripts/release.sh <semver> [release_notes]" >&2
  exit 1
fi

echo "==> [1/4] Running automated test gate..."
swift run GuoQianDeskTestRunner

echo "==> [2/4] Updating VERSION to ${NEW_VERSION} & building signed .app archive..."
echo "$NEW_VERSION" > "$ROOT_DIR/VERSION"
bash "$ROOT_DIR/scripts/build_app.sh"

echo "==> [3/4] Tagging v${NEW_VERSION} and pushing to GitHub..."
git add VERSION CHANGELOG.md
git diff --cached --quiet || git commit -m "chore(release): 发布 v${NEW_VERSION}"
git tag -f "v${NEW_VERSION}"
git push origin main --tags

echo "==> [4/4] Publishing GitHub Release v${NEW_VERSION}..."
gh release create "v${NEW_VERSION}" \
  "$ROOT_DIR/dist/GuoQianDesk-macOS-arm64.zip" \
  "$ROOT_DIR/dist/GuoQianDesk-macOS-arm64.zip.sha256" \
  --title "GuoQianDesk v${NEW_VERSION} · 果签 macOS 桌面端插件" \
  --notes "$NOTES"
