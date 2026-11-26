#!/bin/bash
# 一键安装「工作进度」悬浮窗：如未构建会先自动编译
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="SalaryProgress.app"

# 查找 App：打包目录中的 App > 已构建的 build/ > 现场编译
if [ -d "$DIR/$APP_NAME" ]; then
  SRC="$DIR/$APP_NAME"
else
  if [ ! -d "$DIR/build/$APP_NAME" ] || [ "${REBUILD:-1}" = "1" ]; then
    if ! xcode-select -p >/dev/null 2>&1; then
      echo "❌ 需要先安装 Xcode Command Line Tools：xcode-select --install"
      exit 1
    fi
    echo "→ 正在编译（首次约 1 分钟）…"
    "$DIR/build.sh"
  fi
  SRC="$DIR/build/$APP_NAME"
fi

DEST="/Applications"
if [ ! -w "$DEST" ]; then DEST="$HOME/Applications"; mkdir -p "$DEST"; fi

echo "→ 安装到 $DEST/$APP_NAME"
pkill -x SalaryProgress 2>/dev/null || true
sleep 0.5
rm -rf "$DEST/$APP_NAME"
ditto "$SRC" "$DEST/$APP_NAME"

# 本地签名的 App 不经过 App Store 公证，需要去掉“下载隔离”标记才能直接打开
xattr -dr com.apple.quarantine "$DEST/$APP_NAME" 2>/dev/null || true

open "$DEST/$APP_NAME"
echo "✅ 安装完成！屏幕右上角会出现悬浮窗，菜单栏有 📊 图标。"
echo "   首次启动会打开设置窗口；如需开机自启，在设置中打开即可。"
echo "   老板键：⌃⌥H    卸载：bash \"$DIR/uninstall.sh\""
