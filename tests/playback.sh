#!/bin/bash
set -euo pipefail
export SUNSET_LAB_HOME
SUNSET_LAB_HOME=$(mktemp -d)
trap 'rm -rf "$SUNSET_LAB_HOME"' EXIT
call(){
  printf '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"%s","arguments":%s}}\n' "$1" "$2" |
    zig-out/bin/sunset-lab mcp | jq -er '.result.content[0].text'
}
call sunset_scene '{}' | jq -e '.scene.seconds==12 and .scene.boats==0' >/dev/null
call sunset_set '{"seconds":2,"frame":46,"playing":true,"seed":713}' >/dev/null
sleep .25
call sunset_scene '{}' | jq -e '.frame==47 and .playing==false' >/dev/null
call sunset_set '{"playing":true}' | jq -e '.frame==0 and .scene.seed==713' >/dev/null
call sunset_set '{"randomize":true,"playing":false}' | jq -e '.frame==0 and .playing==false' >/dev/null
test "$(call sunset_set '{"pan":101}')" = InvalidParameters
test "$(call sunset_set '{"expected_revision":0,"tilt":0}')" = RevisionConflict
echo 'PASS defaults, twilight hold, replay and edit guards'
