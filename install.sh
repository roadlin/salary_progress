#!/bin/bash
# 一键安装「工作进度」悬浮窗
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="SalaryProgress.app"

DEST="/Applications"
if [ ! -w "$DEST" ]; then DEST="$HOME/Applications"; mkdir -p "$DEST"; fi

echo "→ 安装到 $DEST/$APP_NAME"
pkill -x SalaryProgress 2>/dev/null || true
sleep 0.5
rm -rf "$DEST/$APP_NAME"
ditto "$DIR/$APP_NAME" "$DEST/$APP_NAME"

# 本地签名的 App 不经过 App Store 公证，需要去掉“下载隔离”标记才能直接打开
xattr -dr com.apple.quarantine "$DEST/$APP_NAME" 2>/dev/null || true

open "$DEST/$APP_NAME"
echo "✅ 安装完成！屏幕右上角会出现悬浮窗，菜单栏有 📊 图标。"
echo "   首次启动会打开设置窗口；如需开机自启，在设置中打开即可。"
echo "   老板键：⌃⌥H    卸载：bash \"$DIR/uninstall.sh\""
