#!/bin/bash
# Baut einmal, startet einen Simulator und prüft darin alles: Tests, Fernsehbilder, Bildschirmfotos.
set -o pipefail; mkdir -p build/shots; A=de.schoenemomente.app; SECONDS=0
# Antwortet ein Befehl nicht, geht es nach der Höchstzeit (Sekunden) weiter, statt den ganzen Lauf aufzuhalten.
limit() { local s=$1 r; shift; perl -e 'alarm shift; exec @ARGV or exit 127' "$s" "$@"; r=$?; [ $r -eq 142 ] && echo "[$SECONDS s] error: keine Antwort nach $s s: ${*:1:4}" >&2; return $r; }
say() { echo "[$SECONDS s] $*"; }
D=$(xcrun simctl list devices available -j | python3 -c "import json,sys;print([x['udid'] for k,v in json.load(sys.stdin)['devices'].items() if 'iOS-27-2' in k for x in v if x['name']=='iPhone 18 Pro'][0])")
XC=(xcodebuild -project SchoeneMomente.xcodeproj -scheme SchoeneMomente -destination "id=$D" -derivedDataPath build/dd -clonedSourcePackagesDirPath build/spm ARCHS=arm64)
limit 1200 "${XC[@]}" build-for-testing | grep -E "error:|BUILD|Undefined|ld:" || exit 1
say gebaut; limit 120 xcrun simctl boot $D; limit 600 xcrun simctl bootstatus $D >/dev/null; say gestartet
limit 300 xcrun simctl install $D build/dd/Build/Products/Debug-iphonesimulator/SchoeneMomente.app
shot() { limit 30 xcrun simctl io $D screenshot build/shots/$1.png 2>&1 | grep error: ; }
run() { echo "[$SECONDS s] $*"; limit 90 xcrun simctl launch $D $A "$@"; }
stop() { limit 30 xcrun simctl terminate $D $A; }
run; sleep 6; shot 0-start; stop
limit 60 xcrun simctl privacy $D grant photos $A
run -seed -render; F="$(xcrun simctl get_app_container $D $A data)/Documents"
for i in $(seq 600); do [ -e "$F/fertig" ] && break; sleep 1; done
[ -e "$F/fertig" ] || { echo "error: Collagen wurden nicht fertig"; sample SchoeneMomente 2 -file build/shots/haenger.txt >/dev/null; BAD=1; }
cat "$F/mediathek"; echo; cat "$F/fertig"; echo; cp "$F"/tv-*.png build/shots/; stop; say gerendert
run -warten; for i in $(seq 240); do [ -e "$F/index" ] && break; sleep 1; done
shot 1-heute; cat "$F/index" || { echo "error: Index wurde nicht fertig"; BAD=1; }; echo; stop
for t in people discover settings; do run -tab $t; sleep 7; shot 1-$t; stop; done
run -tab search -suche 'Himmel Juni 2019'; sleep 9; shot 1-suche; stop
run -fernseher -autostart carousel 4; sleep 12; shot 5-fernbedienung; stop
for s in postcard:1 carousel:4 clip:1; do run -autostart ${s%:*} ${s#*:}; sleep 11; shot 2-${s%:*}; stop; done
run -bedeutung; for i in $(seq 180); do [ -e "$F/bedeutung" ] && break; sleep 1; done; cat "$F/bedeutung"; echo; stop
grep -q "Modell true" "$F/bedeutung" && ! grep -q "Modell fehlt" "$F/bedeutung" || { echo "error: Bedeutungssuche geht nicht"; BAD=1; }
run -wunsch 'Schöne Momente mit bunten Hügeln'; sleep 12; shot 1-wunsch; stop
run -wunsch 'Schöne Momente'; sleep 9; shot 1-rueckfrage; stop
run -leute -wunsch 'Ich und meine Mama im Sommer, ganz ruhig'; sleep 11; shot 1-platzhalter; stop
run -echt; for i in $(seq 90); do [ -e "$F/echt" ] && break; sleep 1; done; cat "$F/echt"; echo; stop; grep -q "offen 0,.*falsch 0" "$F/echt" || { echo "error: Echtheit geht nicht"; BAD=1; }
for p in fernseher aussehen bilder; do run -tab settings -seite $p; sleep 9; shot 1-einstellung-$p; stop; done
run -schmuck -tvlauf -autostart spotlight 3; sleep 10; for i in 1 2 3 4; do sleep 2; shot 7-schmuck-$i; done; stop
run -betrachter; sleep 7; shot 8-tv-video; sleep 7; shot 8-tv-foto; stop
run -gesichter -autostart mosaic 3; sleep 14; shot 6-gesichter; stop
run -sammlung; sleep 8; shot 1-sammlung; stop; run -zahlen; sleep 8; shot 1-zahlen; stop
run -autostart place 1; for i in 1 2 3 4 5 6 7 8 9 10 11; do sleep 1; shot 3-flug-$i; done; stop
# Übergänge im Lauf: mehrere Folien hintereinander, es muss immer ein Bild zu sehen sein.
run -autostart mosaic 3; sleep 2; for i in $(seq 1 24); do sleep 0.5; shot 4-lauf-$i; done; stop; 
run -personen; for i in $(seq 180); do [ -e "$F/personen" ] && break; sleep 1; done; cat "$F/personen" || BAD=1; echo; grep -q "durchgerutscht 0 " "$F/personen" || { echo "error: Ausgeblendete Person ist zu sehen"; BAD=1; }
sleep 4; shot 6-personen; sleep 9; shot 6-fernbedienung; sleep 6; stop
run -tvlauf -autostart alle 0; sleep 6; for i in $(seq 1 50); do sleep 0.4; shot 7-tv-$i; done; stop
run -film; for i in $(seq 300); do [ -e "$F/filmtext" ] && break; sleep 1; done; cat "$F/filmtext"; echo; cp "$F/film.mp4" "$F/weiter.mp4" build/shots/; stop; say fotografiert
limit 1500 "${XC[@]}" -parallel-testing-enabled NO test-without-building | grep -E "error:|Test Case.*(passed|failed)|TEST|Unbekannte"; T=$?
cp ~/Library/Logs/DiagnosticReports/SchoeneMomente*.ips build/shots/ 2>/dev/null; say fertig; exit $((T + ${BAD:-0}))
