#!/bin/bash
# Run under xvfb-run with an isolated Underpaint desktop.
set -euo pipefail
tmp=$(mktemp -d)
export XDG_RUNTIME_DIR=$tmp XDG_CONFIG_HOME=$tmp XDG_STATE_HOME=$tmp SUNSET_LAB_HOME=$tmp/lab
UP=${UNDERPAINT_BIN:-../goober/zig-out/bin/underpaint}
LAB=zig-out/bin/sunset-lab
"$UP" >"$tmp/host.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; wait "$pid" || true; rm -rf "$tmp"' EXIT
for i in {1..100}; do
  id=$("$UP" sessions | sed -n 's/.*"id":"\([^"]*\)".*/\1/p')
  if [ -n "$id" ]; then break; fi
  sleep .1
done
test -n "$id"
sleep .6
call(){ printf '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"%s","arguments":%s}}\n' "$1" "$2"; }
call sunset_set '{"playing":false,"frame":12,"boats":2,"seed":713,"pan":65,"tilt":53}' | "$LAB" mcp
call sunset_export "{\"session_id\":\"$id\"}" | "$LAB" mcp |tee "$tmp/result"
grep -Fq '\"tab\":2' "$tmp/result"
{
 call documents '{"action":"bind","tab_id":2}'
 call layers '{}'
 call timeline '{"action":"inspect"}'
 call canvas_snapshot '{}'
 call timeline '{"action":"seek","frame":37}'
 call canvas_snapshot '{}'
 call timeline '{"action":"seek","frame":288}'
 call canvas_snapshot '{}'
} | "$UP" mcp --session "$id" >"$tmp/replies"
grep -q 'Light on water' "$tmp/replies"
grep -q Sailboats "$tmp/replies"
grep -Fq '\"active\":1,\"bound\":2' "$tmp/replies"
grep -Fq '\"cel_frames\":[1,4,7,10' "$tmp/replies"
echo 'PASS background import, layers and timeline'
mapfile -t snapshots < <(jq -r '.result.content[] | select(.type=="image") | .data' "$tmp/replies")
test "${#snapshots[@]}" -eq 3
poses=(0 12 95)
for i in 0 1 2; do
  pose=${poses[i]}
  echo "${snapshots[i]}" | base64 -d >"$tmp/up.png"
  call sunset_preview "{\"frame\":$pose}" | "$LAB" mcp | jq -r '.result.content[0].data' | base64 -d >"$tmp/lab.png"
  # Allow a single 8-bit step of compositor rounding.
  compare -metric AE -fuzz 0.7% "$tmp/lab.png" "$tmp/up.png" null: 2>"$tmp/metric"
  echo "PASS pose $pose matches Underpaint within rounding"
done
