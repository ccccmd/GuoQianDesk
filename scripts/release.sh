#!/usr/bin/env bash
set -euo pipefail

# 多版本安全发布脚本：
# 用法：bash scripts/release.sh 1.0.1 ["本次版本更新说明"]
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

RAW_VERSION="${1:-}"
NOTES="${2:-详见 CHANGELOG.md}"
NEW_VERSION="${RAW_VERSION#v}"

if [[ -z "$NEW_VERSION" || ! "$NEW_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "错误: 版本号须符合语义化版本 X.Y.Z（例如: bash scripts/release.sh 1.0.1）" >&2
  exit 1
fi

if git rev-parse "v${NEW_VERSION}" >/dev/null 2>&1; then
  echo "错误: Git Tag v${NEW_VERSION} 已存在，拒绝覆盖历史发布标签" >&2
  exit 1
fi

if ! grep -q "## \[${NEW_VERSION}\]" "$ROOT_DIR/CHANGELOG.md"; then
  echo "错误: 请先在 CHANGELOG.md 中补充 ## [${NEW_VERSION}] 更新说明" >&2
  exit 1
fi

# 检查除 VERSION / CHANGELOG.md 外是否有未提交的脏改动
DIRTY_OTHER="$(git status --porcelain | grep -vE ' (VERSION|CHANGELOG\.md)$' || true)"
if [[ -n "$DIRTY_OTHER" ]]; then
  echo "错误: 工作区存在未提交的源码改动，请先提交后再执行发布：" >&2
  echo "$DIRTY_OTHER" >&2
  exit 1
fi

echo "==> [1/4] Running automated test gate..."
swift run GuoQianDeskTestRunner

echo "==> [2/4] Updating VERSION to ${NEW_VERSION} & building signed .app archive..."
printf '%s\n' "$NEW_VERSION" > "$ROOT_DIR/VERSION"
bash "$ROOT_DIR/scripts/build_app.sh"

echo "==> [3/4] Committing version bump, creating tag v${NEW_VERSION}, and pushing..."
git add VERSION CHANGELOG.md
git diff --cached --quiet || git commit -m "chore(release): 发布 v${NEW_VERSION}"
git tag -a "v${NEW_VERSION}" -m "GuoQianDesk v${NEW_VERSION}"
git push origin main
git push origin "v${NEW_VERSION}"

echo "==> [4/4] Ensuring GitHub Release v${NEW_VERSION} assets are uploaded..."
if gh release view "v${NEW_VERSION}" >/dev/null 2>&1; then
  gh release upload "v${NEW_VERSION}" \
    "$ROOT_DIR/dist/GuoQianDesk-macOS-arm64.zip" \
    "$ROOT_DIR/dist/GuoQianDesk-macOS-arm64.zip.sha256" \
    --clobber
else
  gh release create "v${NEW_VERSION}" \
    "$ROOT_DIR/dist/GuoQianDesk-macOS-arm64.zip" \
    "$ROOT_DIR/dist/GuoQianDesk-macOS-arm64.zip.sha256" \
    --title "GuoQianDesk v${NEW_VERSION} · 果签 macOS 桌面端插件" \
    --notes "$NOTES"
fi
