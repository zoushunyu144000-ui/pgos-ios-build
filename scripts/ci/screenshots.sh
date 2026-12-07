#!/usr/bin/env bash
# 在模拟器里按启动参数逐页截图（浅色 + 深色）。用法：screenshots.sh <app路径> <输出目录>
# -pg.sample 用示例数据且不落盘；-pg.now 固定「现在」
set -euo pipefail
APP="$1"
OUT="$2"
BID="com.logos.pgos.app"
NOW="2026-12-09T07:12"
mkdir -p "$OUT"

xcrun simctl boot "$SIM_ID" 2>/dev/null || true
xcrun simctl bootstatus "$SIM_ID" -b
xcrun simctl status_bar "$SIM_ID" override --time "7:12" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
xcrun simctl install "$SIM_ID" "$APP"

shot() {
  local name="$1"; shift
  xcrun simctl terminate "$SIM_ID" "$BID" 2>/dev/null || true
  xcrun simctl launch "$SIM_ID" "$BID" "$@" >/dev/null
  sleep 4
  xcrun simctl io "$SIM_ID" screenshot --type=png "$OUT/$name.png" >/dev/null
  # 偶尔还没画完就拍成一片空白（小于 150KB），多等一会儿重拍一次
  if [ "$(stat -f%z "$OUT/$name.png")" -lt 150000 ]; then
    sleep 4
    xcrun simctl io "$SIM_ID" screenshot --type=png "$OUT/$name.png" >/dev/null
    echo "重拍: $name"
  fi
  echo "截图: $name"
}

xcrun simctl launch "$SIM_ID" "$BID" >/dev/null || true
sleep 10
xcrun simctl io "$SIM_ID" screenshot --type=png "$OUT/00-first-launch-empty.png" >/dev/null || true
xcrun simctl terminate "$SIM_ID" "$BID" 2>/dev/null || true

for MODE in light dark; do
  xcrun simctl ui "$SIM_ID" appearance "$MODE"
  shot "01-today-$MODE"   -pg.sample -pg.now "$NOW" -pg.tab today
  shot "02-week-$MODE"    -pg.sample -pg.now "$NOW" -pg.tab plan
  shot "03-goals-$MODE"   -pg.sample -pg.now "$NOW" -pg.tab plan -pg.plan goals
  shot "04-lists-$MODE"   -pg.sample -pg.now "$NOW" -pg.tab lists
done
xcrun simctl ui "$SIM_ID" appearance light
shot "05-review-light"   -pg.sample -pg.now "$NOW" -pg.tab review
shot "06-goal-light"     -pg.sample -pg.now "$NOW" -pg.tab plan -pg.plan goals -pg.sheet goal
shot "07-ai-light"       -pg.sample -pg.now "$NOW" -pg.tab today -pg.sheet ai
shot "08-template-light" -pg.sample -pg.now "$NOW" -pg.tab plan -pg.sheet template
shot "09-focus-light"    -pg.sample -pg.now "$NOW" -pg.tab today -pg.focus
shot "10-settings-light" -pg.sample -pg.now "$NOW" -pg.tab today -pg.sheet settings

xcrun simctl ui "$SIM_ID" content_size accessibility-extra-extra-extra-large || true
shot "11-today-ax3-light" -pg.sample -pg.now "$NOW" -pg.tab today
xcrun simctl ui "$SIM_ID" content_size large || true