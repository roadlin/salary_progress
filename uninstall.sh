#!/bin/bash
# 卸载「工作进度」悬浮窗（含全部本地配置）
set -uo pipefail
pkill -x SalaryProgress 2>/dev/null || true
for D in /Applications "$HOME/Applications"; do
  [ -d "$D/SalaryProgress.app" ] && rm -rf "$D/SalaryProgress.app" && echo "→ 已删除 $D/SalaryProgress.app"
done
defaults delete com.private.salaryprogress 2>/dev/null && echo "→ 已清除本地配置（含工资数据）"
echo "✅ 卸载完成"
