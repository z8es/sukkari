#!/bin/bash
# Compiles everything, then runs the tests in a simulator, which stays booted for the pictures.
# Simulators on shared Macs sometimes hang for good, so every step has a limit and a stuck one is started again.
set -o pipefail
say() { echo "$(date +%T) $*"; }
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; } # seconds, then the command
mkdir -p build
PROJECT=(-project Sukkari.xcodeproj -scheme Sukkari -derivedDataPath build/dd CODE_SIGNING_ALLOWED=NO)
SHOWN="error:|warning: (var|unused|un)|Test Case.*(failed)|Executed|\*\* |learned from"

say "Compiling"
xcodebuild build-for-testing "${PROJECT[@]}" -destination "generic/platform=iOS Simulator" > build/test.log 2>&1
STATUS=$?
grep -E "$SHOWN" build/test.log | sort -u | tail -60
[ $STATUS = 0 ] || exit $STATUS

ready() {
  ID=$(limit 90 xcrun simctl list devices available | grep -m1 "iPhone" | grep -oE "[0-9A-F-]{36}") && [ -n "$ID" ] || return 1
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

for try in 1 2; do
  say "Testing, try $try"
  limit 900 xcodebuild test-without-building "${PROJECT[@]}" -destination "id=$ID" -parallel-testing-enabled NO 2>&1 \
    | tee -a build/test.log | grep --line-buffered -E "$SHOWN"
  STATUS=$?
  grep -qE "Executed [0-9]+ tests" build/test.log && break # it ran: the result stands, whatever it is
done
say "Done"
exit $STATUS
