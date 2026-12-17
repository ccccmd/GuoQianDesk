#!/usr/bin/env bash
set -euo pipefail

# 双平台（macOS + Windows）统一版本发布脚本：
# 用法：bash scripts/release.sh 2.0.0 ["本次版本更新说明"]
# 推送 vX.Y.Z 标签后，GitHub Actions 自动并行构建 macOS (arm64) 与 Windows (x64) 安装包并汇总发布至同一 Release。
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

RAW_VERSION="${1:-}"
NOTES="${2:-详见 CHANGELOG.md}"
NEW_VERSION="${RAW_VERSION#v}"

if [[ -z "$NEW_VERSION" || ! "$NEW_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "错误: 版本号须符合语义化版本 X.Y.Z（例如: bash scripts/release.sh 2.0.0）" >&2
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

DIRTY_OTHER="$(git status --porcelain | grep -vE ' (VERSION|CHANGELOG\.md|windows/GuoQianDesk\.Windows/GuoQianDesk\.Windows\.csproj)$' || true)"
if [[ -n "$DIRTY_OTHER" ]]; then
  echo "错误: 工作区存在未提交的源码改动，请先提交后再执行发布：" >&2
  echo "$DIRTY_OTHER" >&2
  exit 1
fi

echo "==> [1/3] Running local macOS domain & SQLite test gate..."
swift run GuoQianDeskTestRunner

echo "==> [2/3] Syncing VERSION (${NEW_VERSION}) & verifying macOS .app bundle..."
printf '%s\n' "$NEW_VERSION" > "$ROOT_DIR/VERSION"
sed -i '' -E "s|<Version>[^<]+</Version>|<Version>${NEW_VERSION}</Version>|g" \
  "$ROOT_DIR/windows/GuoQianDesk.Windows/GuoQianDesk.Windows.csproj"
bash "$ROOT_DIR/scripts/build_app.sh"

echo "==> [3/3] Committing version bump & pushing tag v${NEW_VERSION} (triggers macOS + Windows unified CI Release)..."
git add VERSION CHANGELOG.md windows/GuoQianDesk.Windows/GuoQianDesk.Windows.csproj
git diff --cached --quiet || git commit -m "chore(release): 发布双平台 v${NEW_VERSION} (${NOTES})"
git tag -a "v${NEW_VERSION}" -m "GuoQianDesk v${NEW_VERSION} — ${NOTES}"
git push origin main
git push origin "v${NEW_VERSION}"

echo "==> 已推送 v${NEW_VERSION}！GitHub Actions 正在并行编译打包 macOS (arm64) 与 Windows (x64) 双端发行包。"
