#!/usr/bin/env bash
# 建一台与 iPhone 13 逻辑尺寸一致（390×844pt）的模拟器：优先 iPhone 13，其次 iPhone 16e（同尺寸）、iPhone 17。
set -euo pipefail

RUNTIME=$(xcrun simctl list runtimes -j | python3 -c '
import json, sys
rs = [r for r in json.load(sys.stdin)["runtimes"] if r.get("platform") == "iOS" and r.get("isAvailable")]
rs.sort(key=lambda r: [int(p) for p in r["version"].split(".")])
print(rs[-1]["identifier"])
')

TYPE=""
for NAME in "iPhone 13" "iPhone 16e" "iPhone 17" "iPhone 16"; do
  TYPE=$(xcrun simctl list devicetypes -j | python3 -c "
import json, sys
for d in json.load(sys.stdin)['devicetypes']:
    if d['name'] == '$NAME':
        print(d['identifier']); break
")
  if [ -n "$TYPE" ]; then
    echo "模拟器机型: $NAME"
    break
  fi
done

SIM_ID=$(xcrun simctl create "PGOS-CI" "$TYPE" "$RUNTIME")
echo "模拟器: $SIM_ID ($RUNTIME)"
echo "SIM_ID=$SIM_ID" >> "$GITHUB_ENV"
