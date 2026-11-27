#!/bin/bash
# 用演示数据离屏渲染 README 截图（不含任何真实工资 / 配置），输出到 docs/screenshots/
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p build docs/screenshots
export CLANG_MODULE_CACHE_PATH="$(pwd)/build/ModuleCache"

swiftc -O -swift-version 5 \
  -module-cache-path "$CLANG_MODULE_CACHE_PATH" \
  -target "$(uname -m)-apple-macos14.0" \
  -framework AppKit -framework SwiftUI -framework ServiceManagement -framework Carbon \
  Sources/Views.swift Sources/MenuBarIcon.swift Sources/Calculator.swift Sources/Store.swift Sources/Privacy.swift Sources/Updater.swift \
  scripts/screenshots/main.swift \
  -o build/salary-screenshots

./build/salary-screenshots docs/screenshots
