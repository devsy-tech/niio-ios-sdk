#!/usr/bin/env bash
# Runs the demo app in a simulator against a stand-in widget page and checks
# what the SDK hands the page: the URL's parameters, the message listener and
# the bridge (the page's token request and a tapped card reaching the app).
# Then goes back to the chat with a message, which must not load it again.
# Takes screenshots.
#   scripts/smoke-test.sh <simulator udid> <path to NiioDemo.app>
set -uo pipefail
udid="$1"
app="$2"
out="${RUNNER_TEMP:-/tmp}/smoke"
mkdir -p "$out"
root="$(cd "$(dirname "$0")/.." && pwd)"

python3 -m http.server 8765 --bind 127.0.0.1 --directory "$root/scripts/fake-widget" > "$out/server.log" 2>&1 &
server=$!
trap 'kill $server 2>/dev/null' EXIT

xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b > /dev/null
xcrun simctl install "$udid" "$app"
xcrun simctl privacy "$udid" grant microphone ai.niio.demo 2>/dev/null || true

# 1. The store, not connected.
xcrun simctl launch "$udid" ai.niio.demo > /dev/null
sleep 6
xcrun simctl io "$udid" screenshot "$out/1-home.png" > /dev/null
xcrun simctl terminate "$udid" ai.niio.demo || true

# 2. Connected with a widget link: the chat opens on the stand-in page.
payload="$(printf '{"exp":%s,"deployment_id":"1b9d6bcd-bbfd-4b2d-9b5d-ab8dfbbd4bed"}' "$(( $(date +%s) + 3600 ))" | base64 | tr '+/' '-_' | tr -d '=\n')"
link="http://localhost:8765/widget?token=ci.$payload.sig&deployment=1b9d6bcd-bbfd-4b2d-9b5d-ab8dfbbd4bed&theme=light"
xcrun simctl launch --stdout="$out/app.log" --stderr="$out/app.err" "$udid" ai.niio.demo -widgetLink "$link" -returnToChat YES > /dev/null
sleep 12
xcrun simctl io "$udid" screenshot "$out/2-chat.png" > /dev/null
# The page taps a card 14 seconds after it loaded, which closes the chat.
for _ in $(seq 20); do
  grep -q "Tapped: " "$out/app.log" 2>/dev/null && break
  sleep 1
done
sleep 1
xcrun simctl io "$udid" screenshot "$out/3-after-tap.png" > /dev/null
# The demo goes back to the chat 3 seconds after each tap, and says something
# there: first to the page as it was, then (it was on a call) to one loaded again.
loads() { grep -c 'GET /report?loaded=yes' "$out/server.log"; }
for _ in $(seq 15); do
  grep -q 'GET /report?back=yes' "$out/server.log" && break
  sleep 1
done
sleep 1
xcrun simctl io "$udid" screenshot "$out/4-back-in-chat.png" > /dev/null
loads_when_back="$(loads)"
for _ in $(seq 25); do
  [ "$(loads)" -ge 2 ] && break
  sleep 1
done
sleep 3
loads_after_call="$(loads)"
xcrun simctl terminate "$udid" ai.niio.demo || true

# What the page reported.
reports="$(grep -o 'GET /report?[^ ]*' "$out/server.log" | sed 's/GET \/report?//' | python3 -c '
import sys, urllib.parse
for line in sys.stdin:
    for k, v in urllib.parse.parse_qsl(line.strip()):
        print(f"{k}={v}")
')"
echo "$reports"
fail=0
expect() {
  if echo "$reports" | grep -qx "$1"; then
    echo "::notice::smoke ok: $1"
  else
    echo "::error::smoke: expected $1"
    fail=1
  fi
}
expect "token=present"
expect "deployment=1b9d6bcd-bbfd-4b2d-9b5d-ab8dfbbd4bed"
expect "theme=light"
expect "listener=yes"
expect "handler=yes"
expect "token-request=sent"
expect "actions=1"
expect "drag=1"
expect "kept=yes"
expect "back=yes"
count() {
  if [ "$2" = "$3" ]; then
    echo "::notice::smoke ok: $1"
  else
    echo "::error::smoke: $1: the page loaded $2 times, expected $3"
    fail=1
  fi
}
count "back to the chat without loading it again" "$loads_when_back" 1
count "a page with a call going isn't kept" "$loads_after_call" 2
messages="$(echo "$reports" | grep -cx "said=Done: open_product")"
if [ "$messages" = 2 ]; then
  echo "::notice::smoke ok: the app's message reached the page once each time"
else
  echo "::error::smoke: the page heard the app's message $messages times, expected 2"
  fail=1
fi

# Full until the page said the portal has it open small (60% of the screen,
# less the bar and the home indicator).
heights="$(echo "$reports" | sed -n 's/^height=//p' | tr '\n' ' ')"
if echo "$heights" | tr ' ' '\n' | awk '$1 >= 40 && $1 <= 60 { found = 1 } END { exit !found }'; then
  echo "::notice::smoke ok: the panel took its small size (heights: $heights)"
else
  echo "::error::smoke: the panel didn't take its small size (heights: $heights)"
  fail=1
fi

# What the app's event log said (the SDK's events).
echo "--- app log"; cat "$out/app.log" 2>/dev/null
for line in "Chat connected" "Chat opened" "Token received" "Widget asked for a new token: sent" \
  "Chat closed" 'Tapped: open_product \["product_id": "42"\]'; do
  if grep -q "NiioDemo: .*$line\|NiioDemo: $line" "$out/app.log" 2>/dev/null; then
    echo "::notice::smoke ok: app logged \"$line\""
  else
    echo "::error::smoke: the app didn't log \"$line\""
    fail=1
  fi
done
# The chat has to be gone before the app is told, so it can show its own screen.
if ! awk '/Chat closed/ { closed = NR } /Tapped: / { exit !(closed && closed < NR) }' "$out/app.log" 2>/dev/null; then
  echo "::error::smoke: the app heard the tap before the chat closed"
  fail=1
fi
if [ "$fail" != 0 ]; then
  echo "::error::server log: $(tail -c 600 "$out/server.log" | tr '\n' ' ')"
fi
exit "$fail"
