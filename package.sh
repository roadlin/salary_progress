#!/bin/bash
# 构建并打包成 dist/SalaryProgress-<版本>.zip
set -euo pipefail
cd "$(dirname "$0")"

./build.sh
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)"
STAGE="build/stage/SalaryProgress"
ZIP="dist/SalaryProgress-${VERSION}.zip"

rm -rf build/stage "$ZIP"
mkdir -p "$STAGE" dist
ditto build/SalaryProgress.app "$STAGE/SalaryProgress.app"
cp install.sh uninstall.sh README.md "$STAGE/"
chmod +x "$STAGE"/*.sh

xattr -cr "$STAGE"
ditto -c -k --norsrc --keepParent "$STAGE" "$ZIP"
echo "📦 打包完成: $(pwd)/$ZIP ($(du -h "$ZIP" | cut -f1))"
shasum -a 256 "$ZIP"
