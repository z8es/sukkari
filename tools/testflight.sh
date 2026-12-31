#!/bin/bash
# Signs the app on a fresh Mac and sends it to TestFlight. This log is public, so what the tools say stays in a file and
# only the end of it, without names, team numbers or addresses, is shown when a step fails.
set -euo pipefail
LOG=/tmp/testflight.log; : > "$LOG"
BUILD=$((1000 + GITHUB_RUN_NUMBER))
clean() {
  sed -E $'s/\x1b\\[[0-9;]*m//g' | sed -E \
    -e 's/(Apple|iPhone) Distribution: [^"]*/(certificate)/g' \
    -e 's/\(?[A-Z0-9]{10}\)?\.com\./(team).com./g' -e 's/\([A-Z0-9]{10}\)/(team)/g' \
    -e 's/(TEAM|Team|team)([A-Za-z_ -]*[=:] *"?)[A-Z0-9]{10}/\1\2(team)/g' \
    -e 's/[[:alnum:]._%+-]+@[[:alnum:].-]+\.[a-z]+/(address)/g' \
    -e "s/${APP_STORE_CONNECT_KEY_IDENTIFIER:-no key}/(key)/g" -e "s/${APP_STORE_CONNECT_ISSUER_ID:-no issuer}/(issuer)/g"
}
step() {
  local name=$1; shift
  echo "$(date +%T) $name"
  if ! "$@" >> "$LOG" 2>&1; then
    echo "Stopped at: $name"
    { grep -E "error:|ERROR|Error" "$LOG" | tail -25; echo "---"; tail -25 "$LOG"; } | clean | cut -c1-400
    exit 1
  fi
}
unpack() {
  python tools/private.py open /tmp/private && mkdir -p Shared/Fonts Private &&
  cp /tmp/private/*.otf Shared/Fonts/ && cp /tmp/private/owner.txt /tmp/private/link.json Private/ &&
  . /tmp/private/ids.env && export APP_STORE_CONNECT_KEY_IDENTIFIER APP_STORE_CONNECT_ISSUER_ID
}

python3 -m venv /tmp/py; export PATH=/tmp/py/bin:$PATH
step "Tools" pip install -q codemagic-cli-tools==0.73.5
which -s xcodegen || HOMEBREW_NO_AUTO_UPDATE=1 step "XcodeGen" brew install -q xcodegen
step "Key" python tools/private.py asc /tmp/keys/asc.p8
step "Certificate key" python tools/private.py certificate /tmp/keys/certificate.pem
step "Fonts" unpack
APP_STORE_CONNECT_PRIVATE_KEY=$(cat /tmp/keys/asc.p8); export APP_STORE_CONNECT_PRIVATE_KEY

step "Project" xcodegen generate
sed -i '' -E "s/CURRENT_PROJECT_VERSION = [0-9]+;/CURRENT_PROJECT_VERSION = $BUILD;/g" Sukkari.xcodeproj/project.pbxproj
step "Keychain" keychain initialize
step "Certificate and profiles" app-store-connect fetch-signing-files com.z8es.sukkari --type IOS_APP_STORE --certificate-key @file:/tmp/keys/certificate.pem --create
step "Certificate" keychain add-certificates
step "Signing" xcode-project use-profiles
step "Build $BUILD" xcode-project build-ipa --project Sukkari.xcodeproj --scheme Sukkari
step "Send to TestFlight" app-store-connect publish --path "build/ios/ipa/*.ipa"
echo "$(date +%T) Build $BUILD is with Apple."
rm -rf /tmp/keys /tmp/private
