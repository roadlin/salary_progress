#!/bin/bash
# 构建 SalaryProgress.app（Universal：Apple 芯片 + Intel），只需 Command Line Tools
set -euo pipefail
cd "$(dirname "$0")"

APP="build/SalaryProgress.app"
BIN="$APP/Contents/MacOS/SalaryProgress"
export CLANG_MODULE_CACHE_PATH="$(pwd)/build/ModuleCache"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/obj

for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 \
    -module-cache-path "$CLANG_MODULE_CACHE_PATH" \
    -target "${ARCH}-apple-macos14.0" \
    -framework AppKit -framework SwiftUI -framework ServiceManagement -framework Carbon \
    Sources/*.swift \
    -o "build/obj/SalaryProgress-${ARCH}"
done
lipo -create build/obj/SalaryProgress-arm64 build/obj/SalaryProgress-x86_64 -output "$BIN"

cp Info.plist "$APP/Contents/Info.plist"
# 写入版本信息，供「检查更新」对比 GitHub 最新提交、以及一键更新时找到源码目录
PLIST="$APP/Contents/Info.plist"
plutil -insert SPGitCommit -string "$(git rev-parse HEAD 2>/dev/null || echo '')" "$PLIST"
plutil -insert SPSourceDir -string "$(pwd)" "$PLIST"
plutil -insert SPBuildDate -string "$(date '+%Y-%m-%d %H:%M')" "$PLIST"
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "✅ 构建完成: $(pwd)/$APP ($(lipo -archs "$BIN"))"
