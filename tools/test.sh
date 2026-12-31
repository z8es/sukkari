#!/bin/bash
# Compiles everything and runs the tests in a simulator, which stays booted for the pictures.
set -o pipefail
ID=$(xcrun simctl list devices available | grep -m1 "iPhone" | grep -oE "[0-9A-F-]{36}")
echo "$ID" > /tmp/simulator
mkdir -p build
xcrun simctl boot "$ID"; xcrun simctl bootstatus "$ID" -b | tail -1
xcodebuild test -project Sukkari.xcodeproj -scheme Sukkari -destination "id=$ID" -derivedDataPath build/dd -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO 2>&1 \
  | tee build/test.log | grep --line-buffered -E "error:|warning: (var|unused|un)|Test Case.*(failed)|Executed|\*\* |learned from"
