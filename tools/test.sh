#!/bin/bash
# Compiles everything, then runs the tests in a simulator, which stays booted for the pictures.
#   test.sh                both test targets
#   test.sh SukkariTests   one of them; `none` only compiles and starts the simulator
# Simulators on shared Macs sometimes hang for good, so every step has a limit and a stuck one is started again.
set -o pipefail
say() { echo "$(date +%T) $*"; }
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; } # seconds, then the command
mkdir -p build
[[ "${1:-}" == TouchTests* ]] && SCHEME=Touch || SCHEME=Sukkari
PROJECT=(-project Sukkari.xcodeproj -scheme $SCHEME -derivedDataPath build/dd CODE_SIGNING_ALLOWED=NO ARCHS=arm64)
SHOWN="error:|warning: (var|unused|un)|Test Case.*(failed)|TouchTests.*passed|Executed|\*\* |learned from"

# An Xcode before 27 does not know the page-sized widget.
xcodebuild -version | grep -qE "Xcode (2[7-9]|[3-9][0-9])" || sed -i '' '/systemExtraLargePortrait/d' Sources/Widgets/DayWidgets.swift

say "Compiling"
xcodebuild build-for-testing "${PROJECT[@]}" -destination "generic/platform=iOS Simulator" > build/test.log 2>&1
STATUS=$?
grep -E "$SHOWN" build/test.log | sort -u | tail -60
[ $STATUS = 0 ] || exit $STATUS

ready() {
  # SIM_OS and SIM_NAME, as in "iOS-18-6" and "iPhone 16 Pro", or else the first iPhone there is.
  ID=$(limit 90 xcrun simctl list -j devices available | python3 -c '
import json, sys
all = [(k, x) for k, v in sorted(json.load(sys.stdin)["devices"].items()) if "iOS" in k for x in v if x["name"].startswith("iPhone")]
print(([x["udid"] for k, x in all if sys.argv[1] in k and x["name"] == sys.argv[2]] + [x["udid"] for k, x in all] + [""])[0])' "${SIM_OS:-none}" "${SIM_NAME:-none}") && [ -n "$ID" ] || return 1
  limit 90 xcrun simctl boot "$ID" >/dev/null 2>&1
  limit 240 xcrun simctl bootstatus "$ID" -b > build/boot.log 2>&1
}
for try in 1 2 3 4; do
  say "Simulator, try $try"
  ready && break
  tail -2 build/boot.log 2>/dev/null; ID=
  pkill -9 -f CoreSimulator; pkill -9 simctl; sleep 8
done
[ -n "$ID" ] || { say "No simulator would start"; exit 1; }
echo "$ID" > /tmp/simulator

# Seconds, then a command. Its words go straight to the log: a pipe would wait for every child a killed command leaves.
run() {
  local end=$((SECONDS + $1)) pid; shift
  "$@" >> build/test.log 2>&1 & pid=$!
  while kill -0 $pid 2>/dev/null; do
    if (( SECONDS > end )); then pkill -9 -P $pid; kill -9 $pid; say "Out of time"; return 124; fi
    sleep 3
  done
  wait $pid
}
WORST=0
[ "${1:-}" = none ] && exit 0
for part in ${*:-SukkariTests WidgetTests}; do
  say "$part"; FROM=$(wc -l < build/test.log)
  run "${LIMIT:-2400}" xcodebuild test-without-building "${PROJECT[@]}" -destination "id=$ID" -parallel-testing-enabled NO -only-testing:"$part" || WORST=$?
  tail -n +"$((FROM + 1))" build/test.log | grep -E "$SHOWN|PictureTests.*passed"
done
say "Done"
exit $WORST
