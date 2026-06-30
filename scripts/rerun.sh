#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="PerfectPixel Floating"
BUNDLE_ID="local.perfectpixel.floating"

# 关闭已运行的实例
if pgrep -x "PerfectPixel Floating" > /dev/null 2>&1; then
  echo "→ 正在关闭 $APP_NAME ..."
  osascript -e "tell application \"$APP_NAME\" to quit" 2>/dev/null || true
  # 等待进程退出，最多等 3 秒
  for i in {1..30}; do
    pgrep -x "PerfectPixel Floating" > /dev/null 2>&1 || break
    sleep 0.1
  done
  # 如果还没退出，强制 kill
  if pgrep -x "PerfectPixel Floating" > /dev/null 2>&1; then
    pkill -x "PerfectPixel Floating" 2>/dev/null || true
    sleep 0.5
  fi
  echo "✓ 已关闭"
fi

# 重新编译并打开
"$ROOT_DIR/scripts/run.sh"
