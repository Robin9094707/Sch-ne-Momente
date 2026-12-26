#!/bin/bash
# Aufruf: tools/simulator.sh tests|fotos|tv – die drei Teile laufen im CI parallel.
set -o pipefail; mkdir -p build/shots; MODE=$1; A=de.schoenemomente.app
SECONDS=0; say() { echo "[$SECONDS s] $*"; }
D=$(xcrun simctl list devices available -j | python3 -c "import json,sys;print([x['udid'] for k,v in json.load(sys.stdin)['devices'].items() if 'iOS-27-2' in k for x in v if x['name']=='iPhone 18 Pro'][0])")
XC=(xcodebuild -project SchoeneMomente.xcodeproj -scheme SchoeneMomente -destination "id=$D" -derivedDataPath build/dd -clonedSourcePackagesDirPath build/spm ARCHS=arm64)
[ $MODE = tests ] && WHAT=build-for-testing || WHAT=build
"${XC[@]}" $WHAT | grep -E "error:|BUILD|Undefined|ld:" || exit 1
say gebaut; xcrun simctl boot $D; xcrun simctl bootstatus $D >/dev/null; say gestartet
if [ $MODE = tests ]; then "${XC[@]}" -parallel-testing-enabled NO test-without-building | grep -E "error:|Test Case|TEST|Executed"; exit; fi
xcrun simctl install $D build/dd/Build/Products/Debug-iphonesimulator/SchoeneMomente.app
# Mehr Testbilder in verschiedenen Formaten
mkdir -p build/media; n=0; for f in $(ls /System/Library/Desktop\ Pictures/*.{heic,jpg} 2>/dev/null | tr ' ' '?' | head -8); do n=$((n+1))
  sips -s format jpeg -Z 2400 $f --out build/media/$n.jpg >/dev/null 2>&1; [ $((n%2)) = 0 ] && sips -c 1300 980 build/media/$n.jpg >/dev/null 2>&1; done
xcrun simctl addmedia $D build/media/*.jpg; ls build/media
shot() { xcrun simctl io $D screenshot ${3:-} build/shots/$1.png 2>/dev/null; }
run() { xcrun simctl launch $D $A "$@"; }
stop() { xcrun simctl terminate $D $A; }
if [ $MODE = fotos ]; then
  run; sleep 5; shot 0-start; stop
  xcrun simctl privacy $D grant photos $A; run; sleep 8; shot 1-home; stop
  for s in mosaic:4 prints:3 editorial:3 hero:1; do run -autostart ${s%:*} ${s#*:}; sleep 9; shot 2-${s%:*}; stop; done
else
  xcrun simctl privacy $D grant photos $A
  run -render; F="$(xcrun simctl get_app_container $D $A data)/Documents"
  for i in $(seq 40); do [ -e "$F/fertig" ] && break; sleep 1; done; cp "$F"/tv-*.png build/shots/; stop; say gerendert
  cat "$F/fertig"
  ls "$DEVELOPER_DIR/Applications" "$DEVELOPER_DIR/../Applications" 2>/dev/null; xcrun simctl io 2>&1 | grep -iE -A3 "display|external" | head -30
  xcrun simctl help 2>&1 | head -80; xcrun simctl io $D enumerate | grep -iE -A12 "class: Display$" | head -80
  run -autostart mosaic 4; sleep 10; shot 3-fernbedienung; xcrun simctl io $D screenshot --display=external build/shots/3-fernseher.png || true
  stop
fi
cp ~/Library/Logs/DiagnosticReports/SchoeneMomente*.ips build/shots/ 2>/dev/null; say fertig
