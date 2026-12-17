#!/bin/bash
# InputGuard 打包部署脚本
# 每次运行自动递增 Marketing 的 patch 版本（如 1.0.0→1.0.1）与 build 号；--marketing 可显式指定版本。
# 用法:
#   ./scripts/build.sh                          marketing patch +1、build+1、构建、打包、部署到 /Applications
#   ./scripts/build.sh --marketing 1.1.0        同时设置 Marketing 版本
#   ./scripts/build.sh --no-deploy              只构建打包，不部署
#   ./scripts/build.sh --deploy-dir /some/path  自定义部署目录
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SCHEME=InputGuard
CONFIG=Release
DEPLOY_DIR=/Applications
DO_DEPLOY=1
NEW_MARKETING=
DERIVED_DATA="$ROOT/build/.derived-data"
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

# 注销 bundle 及其内部嵌套的 .app（如 Sparkle 的 Updater.app）的 Launch Services 注册
unregister_bundle() {
  local app="$1" nested
  [ -d "$app" ] || return 0
  while IFS= read -r nested; do
    [ -z "$nested" ] && continue
    [ -x "$LSREG" ] && "$LSREG" -u "$nested" >/dev/null 2>&1 || true
  done < <(find "$app" -name '*.app' -type d 2>/dev/null)
  [ -x "$LSREG" ] && "$LSREG" -u "$app" >/dev/null 2>&1 || true
}

# 清理构建遗留的 .app 副本，避免 Launch Services 把每个路径当成独立应用
cleanup_stale_copies() {
  local p
  for p in "$ROOT/build/$SCHEME.app" "$ROOT/build/Build"; do
    if [ -d "$p" ]; then
      unregister_bundle "$p"
      rm -rf "$p"
      echo "  已清理: $p"
    fi
  done
  while IFS= read -r p; do
    [ -z "$p" ] && continue
    unregister_bundle "$p"
    rm -rf "$p"
    echo "  已清理: $p"
  done < <(find "$HOME/Library/Developer/Xcode/DerivedData" -path "*/Build/Products/*/$SCHEME.app" -type d 2>/dev/null)
}

while [ $# -gt 0 ]; do
  case "$1" in
    --marketing) NEW_MARKETING="$2"; shift 2 ;;
    --no-deploy) DO_DEPLOY=0; shift ;;
    --deploy-dir) DEPLOY_DIR="$2"; shift 2 ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "未知参数: $1" >&2; exit 1 ;;
  esac
done

for t in xcodegen xcodebuild ditto; do
  command -v "$t" >/dev/null 2>&1 || { echo "缺少工具: $t" >&2; exit 1; }
done

MARKETING="$(grep MARKETING_VERSION project.yml | head -1 | cut -d '"' -f 2)"
BUILD="$(grep CURRENT_PROJECT_VERSION project.yml | head -1 | cut -d '"' -f 2)"
[ -n "$MARKETING" ] && [ -n "$BUILD" ] || { echo "读取版本号失败" >&2; exit 1; }

NEW_BUILD=$((BUILD + 1))
if [ -n "$NEW_MARKETING" ]; then
  MARKETING="$NEW_MARKETING"
else
  # 默认自动递增 patch：major.minor.patch -> major.minor.(patch+1)
  IFS='.' read -r MAJ MIN PAT <<< "$MARKETING"
  PAT="${PAT:-0}"
  MARKETING="$MAJ.$MIN.$((PAT + 1))"
fi

sed -i '' "s|MARKETING_VERSION: .*|MARKETING_VERSION: \"$MARKETING\"|" project.yml
sed -i '' "s|CURRENT_PROJECT_VERSION: .*|CURRENT_PROJECT_VERSION: \"$NEW_BUILD\"|" project.yml
echo "版本已递增: $MARKETING ($NEW_BUILD)"

echo "[1/5] 生成 Xcode 工程..."
xcodegen generate >/dev/null

echo "[2/5] Release 构建..."
xcodebuild -project InputGuard.xcodeproj -scheme "$SCHEME" -configuration "$CONFIG" \
  -derivedDataPath "$DERIVED_DATA" -quiet build

APP="$DERIVED_DATA/Build/Products/$CONFIG/$SCHEME.app"
[ -d "$APP" ] || { echo "找不到构建产物: $APP" >&2; exit 1; }

echo "[3/5] 打包 zip..."
mkdir -p build
ZIP="build/InputGuard-$MARKETING-$NEW_BUILD.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

if [ "$DO_DEPLOY" = 1 ]; then
  echo "[4/5] 部署到 $DEPLOY_DIR/$SCHEME.app ..."
  APP_BIN="$DEPLOY_DIR/$SCHEME.app/Contents/MacOS/$SCHEME"
  if pgrep -f "$APP_BIN" >/dev/null 2>&1; then
    echo "检测到 $SCHEME 正在运行，尝试优雅退出..."
    osascript -e "tell application \"$SCHEME\" to quit" >/dev/null 2>&1 || true
    for i in 1 2 3 4 5; do
      pgrep -f "$APP_BIN" >/dev/null 2>&1 || break
      sleep 1
    done
    if pgrep -f "$APP_BIN" >/dev/null 2>&1; then
      echo "错误: $SCHEME 仍在运行，请先手动退出后再运行本脚本。" >&2
      exit 1
    fi
  fi
  mkdir -p "$DEPLOY_DIR"
  rm -rf "$DEPLOY_DIR/$SCHEME.app"
  cp -R "$APP" "$DEPLOY_DIR/$SCHEME.app"
  echo "已部署: $DEPLOY_DIR/$SCHEME.app"
else
  echo "[4/5] 跳过部署 (--no-deploy)"
fi

echo "[5/5] 清理构建中间副本..."
unregister_bundle "$APP"
cleanup_stale_copies
rm -rf "$DERIVED_DATA"

echo ""
echo "完成: 版本 $MARKETING ($NEW_BUILD)"
echo "zip: $ROOT/$ZIP"
echo "提示: project.yml / project.pbxproj 版本号已更新，记得 git commit"
