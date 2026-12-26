#!/bin/bash
# Baut für den Simulator, führt die Tests aus und macht Bildschirmfotos von iPhone und Fernseher.
set -o pipefail; mkdir -p build/shots
D=$(xcrun simctl list devices available -j | python3 -c "import json,sys;print([x['udid'] for k,v in json.load(sys.stdin)['devices'].items() if 'iOS-27-2' in k for x in v if x['name']=='iPhone 18 Pro'][0])")
xcrun simctl boot $D &
xcodebuild -project SchoeneMomente.xcodeproj -scheme SchoeneMomente -destination "id=$D" -derivedDataPath build/dd -clonedSourcePackagesDirPath build/spm ARCHS=arm64 build-for-testing | grep -E "error:|BUILD|Undefined|ld:" || exit 1
wait; xcrun simctl bootstatus $D
A=de.schoenemomente.app
xcrun simctl install $D build/dd/Build/Products/Debug-iphonesimulator/SchoeneMomente.app
xcrun simctl launch $D $A; sleep 4; xcrun simctl io $D screenshot build/shots/0-start.png; xcrun simctl terminate $D $A
xcrun simctl privacy $D grant photos $A
xcrun simctl launch $D $A; sleep 8; xcrun simctl io $D screenshot build/shots/1-home.png; xcrun simctl terminate $D $A
for s in mosaic:4 prints:3 editorial:3 hero:1; do
  xcrun simctl launch --stdout="$PWD/build/shots/log-${s%:*}.txt" $D $A -autostart ${s%:*} ${s#*:}; sleep 11
  xcrun simctl io $D screenshot build/shots/2-${s%:*}.png; xcrun simctl terminate $D $A
done
cp ~/Library/Logs/DiagnosticReports/SchoeneMomente*.ips build/shots/ 2>/dev/null
xcodebuild -project SchoeneMomente.xcodeproj -scheme SchoeneMomente -destination "id=$D" -derivedDataPath build/dd -clonedSourcePackagesDirPath build/spm ARCHS=arm64 test-without-building | grep -E "error:|Test Case|TEST|Executed"
