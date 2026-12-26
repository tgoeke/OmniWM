#!/bin/sh
# SYNTHETIC. A stand-in for osctl, written by hand from the 0.9.6 wire models. It contains no captured data.
# FAKE_STATE is a folder. `mode` in it selects the behavior; every call is appended to `calls`.
#
# The MARKER strings sit where real output can carry window titles or user text. osrec must never write them.
state="${FAKE_STATE:-$(cat "$0.state")}"
mode="$(cat "$state/mode" 2>/dev/null || echo ok)"
echo "$*" >> "$state/calls"
[ -z "$OMNIWM_SOCKET" ] || echo "inherited a socket" >> "$state/calls"
echo "MARKER-STDERR a title on standard error" >&2

fail() { printf '{"ok":false,"source":"cli","status":"error","code":"%s","message":"MARKER-MESSAGE","exitCode":%s}\n' "$1" "$2"; exit "$2"; }
reject() { printf '{"version":25,"id":"x","kind":"%s","ok":false,"status":"error","code":"%s"}\n' "$1" "$2"; exit 1; }

case "$mode" in
  down) fail transport_failure 2 ;;
  invalid) fail invalid_arguments 3 ;;
  internal) fail internal_error 4 ;;
  mismatch) reject "$1" protocol_mismatch ;;
  unauthorized) reject "$1" unauthorized ;;
  rejected) reject "$1" busy ;;
  hung) sleep 600 ;;
  crash) kill -SEGV $$ ;;
esac

ok() { printf '{"version":25,"id":"x","kind":"%s","ok":true,"status":"success","result":{"kind":"%s","payload":%s}}\n' "$1" "$2" "$3"; }

case "$1 $2" in
  "query windows")
    [ "$mode" = truncated ] && { printf '{"version":25,"ok":true,"result":{"kind":"windows","payload":{"windows":[{"title":"MARKER-TITLE'; exit 0; }
    if [ "$mode" = huge ]; then
      /usr/bin/awk 'BEGIN {
        printf "{\"ok\":true,\"kind\":\"query\",\"result\":{\"kind\":\"windows\",\"payload\":{\"windows\":["
        pad = sprintf("%1000s", "MARKER-TITLE")
        for (i = 1; i <= 5000; i++) printf "%s{\"windowId\":%d,\"pid\":7,\"isVisible\":true,\"title\":\"%s\"}", (i > 1 ? "," : ""), i, pad
        printf "]}}}\n" }'
      exit 0
    fi
    ok query windows '{"windows":[
      {"id":"ow_1","pid":501,"windowId":11,"title":"MARKER-TITLE","app":{"name":"Editor","bundleId":"com.example.editor"},
       "workspace":{"id":"W1","rawName":"1","displayName":"MARKER-WORKSPACE","number":1},"display":{"id":"display:1","name":"Panel","isMain":true},
       "frame":{"x":0,"y":0,"width":800,"height":600},"mode":"tiling","layoutReason":"standard","isVisible":true,"isAppHidden":false,"columnIndex":0},
      {"id":"ow_2","pid":900,"windowId":12,"app":{"name":"MARKER-HOSTED","bundleId":"com.example.hosted-script"},
       "workspace":{"id":"W1","rawName":"1","displayName":"MARKER-WORKSPACE"},"isVisible":true,"mode":"floating"},
      {"id":"ow_3","pid":502,"windowId":13,"app":{"name":"MARKER-HOSTED","bundleId":"MARKER free text"},"isVisible":false,"hiddenReason":"MARKER free text"},
      {"id":"ow_4","title":"MARKER-TITLE"}]}' ;;
  "query displays")
    ok query displays '{"displays":[{"id":"display:1","name":"Panel","uuid":"00000000-0000-0000-0000-000000000001","isMain":true,
      "frame":{"x":0,"y":0,"width":1600,"height":1000},"visibleFrame":{"x":0,"y":0,"width":1600,"height":975},"orientation":"horizontal",
      "activeWorkspace":{"id":"W1","rawName":"1","displayName":"MARKER-WORKSPACE"}}]}' ;;
  "query workspaces")
    ok query workspaces '{"workspaces":[{"id":"W1","rawName":"1","displayName":"MARKER-WORKSPACE","layout":"niri","display":{"id":"display:1"},"isVisible":true}]}' ;;
  "version --format") ok version version '{"protocolVersion":25,"appVersion":"0.9.6","gitHash":"abc1234"}' ;;
  "subscribe "*)
    ok subscribe subscribed '{"channels":["windows-changed"]}'
    # Ends when the test removes `up`, like a socket that closes when OmniSpaceWM quits.
    while [ -e "$state/up" ]; do
      printf '{"version":25,"id":"e","kind":"event","channel":"windows-changed","ok":true,"status":"success","result":{"kind":"windows","payload":{"windows":[{"title":"MARKER-TITLE"}]}}}\n'
      sleep 0.2
    done
    fail transport_failure 2 ;;
  *) fail invalid_arguments 3 ;;
esac
