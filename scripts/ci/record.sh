#!/usr/bin/env bash
# 录一段「所有页面和功能」的自动演示视频（App 用 -pg.tour 自己按顺序走一遍）。
# 用法：record.sh <输出目录>（要先跑过 screenshots.sh，App 已装进模拟器）
set -uo pipefail
OUT="$1"
BID="com.logos.pgos.app"
mkdir -p "$OUT"

xcrun simctl status_bar "$SIM_ID" override --time "7:12" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
xcrun simctl ui "$SIM_ID" appearance light
xcrun simctl ui "$SIM_ID" content_size large || true
xcrun simctl terminate "$SIM_ID" "$BID" 2>/dev/null || true

xcrun simctl io "$SIM_ID" recordVideo --codec=h264 --force "$OUT/精进-全部页面演示.mp4" &
REC=$!
sleep 2
xcrun simctl launch "$SIM_ID" "$BID" -pg.sample -pg.now "2026-12-09T07:12" -pg.tab today -pg.tour >/dev/null
# 演示大约 110 秒，多留一点
sleep 130
kill -INT $REC
wait $REC 2>/dev/null || true
ls -lh "$OUT" || true
