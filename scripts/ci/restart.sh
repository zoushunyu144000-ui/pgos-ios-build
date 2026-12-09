#!/usr/bin/env bash
# 模拟器里真实实测：旧 v1 数据迁移 + 杀进程重启保留。用法：restart.sh <输出目录>
set -uo pipefail
OUT="$1"; BID="com.logos.pgos.app"; mkdir -p "$OUT"
FIX=/tmp/pgos-v1-fixture.json
[ -f "$FIX" ] || { echo "缺夹具 $FIX" | tee "$OUT/结果.txt"; exit 1; }
xcrun simctl terminate "$SIM_ID" "$BID" 2>/dev/null || true
xcrun simctl launch "$SIM_ID" "$BID" >/dev/null; sleep 3
xcrun simctl terminate "$SIM_ID" "$BID" 2>/dev/null || true
C=$(xcrun simctl get_app_container "$SIM_ID" "$BID" data)
D="$C/Library/Application Support"; mkdir -p "$D"
cp "$FIX" "$D/pgos-data.json"
echo "旧文件 version: $(python3 -c "import json;print(json.load(open('$D/pgos-data.json'))['version'])")" | tee "$OUT/结果.txt"
xcrun simctl launch "$SIM_ID" "$BID" -pg.tab lists >/dev/null; sleep 5
xcrun simctl io "$SIM_ID" screenshot --type=png "$OUT/R1-首次打开旧数据-清单页.png" >/dev/null
xcrun simctl terminate "$SIM_ID" "$BID"; sleep 1
cp "$D/pgos-data.json" "$OUT/迁移后.json"
python3 - "$OUT/迁移后.json" >> "$OUT/结果.txt" <<'PY'
import json,sys
d=json.load(open(sys.argv[1]))
print("迁移后 version:",d.get("version"),"revision:",d.get("revision"),"timeZoneID:",d.get("timeZoneID"))
for t in d["tasks"]: print("任务:",t["title"],"清单:",t["list"],"id:",t["id"])
for c in d["completions"]: print("完成记录:",c.get("title"),"taskID:",c.get("taskID"))
PY
xcrun simctl launch "$SIM_ID" "$BID" -pg.tab lists >/dev/null; sleep 5
xcrun simctl io "$SIM_ID" screenshot --type=png "$OUT/R2-杀进程重启后-清单页.png" >/dev/null
xcrun simctl terminate "$SIM_ID" "$BID"; sleep 1
cp "$D/pgos-data.json" "$OUT/重启后.json"
if cmp -s "$OUT/迁移后.json" "$OUT/重启后.json"; then echo "重启后文件与迁移后逐字节一致：是" >> "$OUT/结果.txt"; else echo "重启后文件与迁移后逐字节一致：否" >> "$OUT/结果.txt"; fi
ls "$D" >> "$OUT/结果.txt"
cat "$OUT/结果.txt"