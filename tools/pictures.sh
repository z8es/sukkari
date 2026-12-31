#!/bin/bash
# Opens the app in the simulator with invented readings and photographs each screen. CI only.
set -u
APP=$(find build/dd/Build/Products -maxdepth 2 -name "Sukkari.app" | head -1)
OUT=build/shots; mkdir -p "$OUT"
export PACE=${PACE:-1} # how many times slower than a good Mac this one is
sim() { perl -e 'alarm(shift() * $ENV{PACE}); exec @ARGV' "$@"; } # seconds, then the command: a stuck simulator must not eat build minutes
for f in /tmp/sukkari-shots/*.png; do sips -s format jpeg -s formatOptions 88 "$f" --out "$OUT/$(basename "${f%.png}").jpg" >/dev/null; done
shoot() { # simulator, name, arguments
  local id=$1 name=$2; shift 2
  echo "$(date +%T) $name"
  sim 20 xcrun simctl terminate "$id" com.z8es.sukkari >/dev/null 2>&1
  sim 60 xcrun simctl launch "$id" com.z8es.sukkari -demo "$@" >/dev/null
  sleep $(( ${WAIT:-9} * PACE ))
  sim 30 xcrun simctl io "$id" screenshot "/tmp/$name.png" >/dev/null 2>&1
  sips -s format jpeg -s formatOptions 82 -Z 1500 "/tmp/$name.png" --out "$OUT/$name.jpg" >/dev/null
}
ready() {
  echo "$(date +%T) ready $1"
  sim 120 xcrun simctl boot "$1" 2>/dev/null; sim 240 xcrun simctl bootstatus "$1" -b >/dev/null
  sim 20 xcrun simctl status_bar "$1" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4
  sim 60 xcrun simctl install "$1" "$APP"
  sim 20 xcrun simctl privacy "$1" grant camera com.z8es.sukkari # or its question covers every picture after the first meal
}
ID=$(cat /tmp/simulator); ready "$ID"
sim 90 xcrun simctl launch "$ID" com.z8es.sukkari -demo >/dev/null; sleep $(( 5 * PACE ))
shoot "$ID" now
shoot "$ID" balance -scroll 1
shoot "$ID" doses -scroll 2
shoot "$ID" day -day
shoot "$ID" touched -touched
shoot "$ID" falling -falling
shoot "$ID" insights -insights
WAIT=11 shoot "$ID" insights-2 -insights -scroll 2
WAIT=11 shoot "$ID" insights-3 -insights -scroll 4
WAIT=11 shoot "$ID" meals -insights -scroll 7
WAIT=11 shoot "$ID" steps -insights -scroll 8
shoot "$ID" report -report
shoot "$ID" meal -meal
shoot "$ID" camera -camera
shoot "$ID" habits -camera -habits
shoot "$ID" guess -guess
WAIT=11 shoot "$ID" lows -insights -scroll 9
WAIT=11 shoot "$ID" expected -insights -scroll 10
shoot "$ID" plates -plates
shoot "$ID" coach -coach
shoot "$ID" cloud -coach -cloud
shoot "$ID" chat -chat
shoot "$ID" setup -setup
shoot "$ID" settings -settings
shoot "$ID" logged -logged
shoot "$ID" muted -muted -falling
if [ "${SMALL_PHONE:-0}" = 1 ]; then
  RUNTIME=$(xcrun simctl list runtimes | grep -E "^iOS" | tail -1 | grep -oE "com\.apple\.\S+")
  SMALL=$(sim 60 xcrun simctl create small "iPhone SE (3rd generation)" "$RUNTIME" 2>/dev/null) && ready "$SMALL" && { WAIT=8 shoot "$SMALL" se-now; shoot "$SMALL" se-insights -insights; }
fi
ls "$OUT" | wc -l
# In Codemagic also as text in the log, small, so they can be looked at from the build page itself.
[ -n "${CM_BUILD_ID:-}" ] || exit 0
for f in "$OUT"/*.jpg; do
  n=$(basename "$f" .jpg)
  case "$n" in w-*) sips -s format jpeg -s formatOptions 55 "$f" --out /tmp/small.jpg >/dev/null;; *) sips -s format jpeg -s formatOptions 50 -Z 1250 "$f" --out /tmp/small.jpg >/dev/null;; esac
  echo "PIC $n $(base64 -i /tmp/small.jpg | tr -d '\n') END"
done
