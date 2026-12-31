#!/bin/bash
# Builds the app for a real iPhone in the release form, unsigned, and lists what Apple looks at when a build arrives.
set -o pipefail
which -s xcodegen || HOMEBREW_NO_AUTO_UPDATE=1 brew install -q xcodegen
xcodegen generate || exit 1
mkdir -p build
xcodebuild archive -project Sukkari.xcodeproj -scheme Sukkari -destination generic/platform=iOS -archivePath build/Sukkari.xcarchive CODE_SIGNING_ALLOWED=NO > build/phone.log 2>&1
STATUS=$?
grep -E "error:|warning: |\*\* " build/phone.log | sort -u | tail -60
[ $STATUS = 0 ] || exit $STATUS
APP=build/Sukkari.xcarchive/Products/Applications/Sukkari.app
{
  echo "size: $(du -sh "$APP" | cut -f1)"
  for part in "$APP" "$APP/PlugIns/SukkariWidgets.appex"; do
    echo "== $(basename "$part")"; ls "$part" | tr '\n' ' '; echo
    plutil -convert json -o - "$part/Info.plist" | python3 -c "
import json, sys
d = json.load(sys.stdin)
for k in ('CFBundleIdentifier', 'CFBundleShortVersionString', 'CFBundleVersion', 'MinimumOSVersion', 'DTXcode', 'DTSDKName', 'CFBundleIcons', 'UIDeviceFamily', 'ITSAppUsesNonExemptEncryption', 'UIBackgroundModes', 'NSExtension', 'UIAppFonts', 'UILaunchScreen'): print(' ', k, d.get(k))
print('  texts:', [k for k in d if k.endswith('UsageDescription')])"
    echo "  intents' data: $(ls "$part/Metadata.appintents" 2>/dev/null | tr '\n' ' ')"
    find "$part" -maxdepth 2 -name "extract.actionsdata" -exec python3 -c "
import json, sys
d = json.load(open(sys.argv[1])); print('  intents:', sorted(d.get('actions', {})))" {} \;
  done
} | tee build/phone.txt
