# Schöne Momente: Übergabe für die Weiterarbeit

iOS-27-App (SwiftUI, Swift 5 Modus, XcodeGen) zum Sideloaden. Was sie kann, steht in `README.md`. Antworten bitte auf Deutsch und ohne Fachsprache.

## Vorgaben des Besitzers

- Hochwertig und schön, aber effizient gebaut. Die App muss flüssig laufen und darf nicht überladen sein.
- Die Show bleibt nie hängen, wird nie dunkel und zeigt keine Ladehinweise. Auf dem Fernseher keine schwarzen Streifen.
- Bildtexte nennen Namen oder „ihr/euch“, nie „2 Personen“, und nur, was wirklich zu sehen ist. Keine Beispiele in KI-Anweisungen: Das Modell schreibt sie ab.
- Ausgeblendete Menschen dürfen nirgends auftauchen, auch nicht in Titelbildern, Filmen und Suchen. Jeder neue Weg zu Bildern muss durch `AppModel.allows`.
- Gesichter nie halb zeigen (`LayoutEngine.frame`).
- Nach jedem Update die IPA direkt in den Chat schicken, sobald der Bau durch ist, und ehrlich sagen, was geprüft ist und was nicht.
- Das Repository ist öffentlich: keine echten Namen, Mailadressen oder privaten Daten in Code, Tests, Texten oder Commits.

## Bauen und prüfen

- Jeder Push startet `.github/workflows/build.yml` (Läufer `xcode-27`). Die IPA liegt nach etwa 4 Minuten als Artefakt `SchoeneMomente-IPA` bereit, die Prüfung im Simulator dauert danach noch 25 bis 60 Minuten.
- Ein neuer Push bricht den laufenden Lauf ab. Mit `[skip ci]` oder reinen `.md`-Änderungen passiert das nicht. Neu starten: `gh api -X POST repos/OWNER/REPO/actions/workflows/build.yml/dispatches -f ref=BRANCH`.
- Version in `project.yml`, die Buildnummer ist die Laufnummer.
- Fällt ein Läufer aus (Schritt „Bauen“ ohne Ergebnis und ohne Protokoll), den Lauf neu starten. Erst das Protokoll ansehen.
- Hängt die Prüfung, bricht der Schritt nach 80 Minuten ab. Wie weit sie kam, steht in `protokoll.txt` im Artefakt `Simulator`.
- `tools/simulator.sh` startet die App mit Debug-Parametern (`DebugLaunch` in `App/SchoeneMomenteApp.swift`), macht Bildschirmfotos (Artefakt `Simulator`) und führt `Tests/` aus. Die Bilder immer ansehen, nicht nur die Tests.
- Unter Linux ist nur eine Syntaxprüfung möglich (`swiftc -frontend -parse`). Reine Logik wie `LayoutEngine` lässt sich dort mit `import Foundation` statt `CoreGraphics` übersetzen und testen.
- `tools/clip.py` erzeugt beim Bauen das Bild-Text-Modell nach `App/Resources/Modell` (nicht im Repository, liegt im Actions-Cache). Es braucht genau die Versionen aus dem Workflow, neuere torch-Fassungen haben kein `torch.jit.trace`.

## Aufbau

- `App/Core`: Regeln ohne Oberfläche. `AppModel` (Mitte von allem), `Veil` (wer gezeigt werden darf), `LayoutEngine`, `Search` (Satz zu Filter), `Meaning` (Schwellen der Beschreibungssuche), `Direction` (Übergänge, Effekte, Stimmung), `Models` (Einstellungen samt Migration, aktuell Version 7), `Origin` (stammt ein Bild aus einer Kamera?), `Likeness` (fast gleiche Bilder, verbrauchte Bilder), `Dialog` (Platzhalter für unbekannte Menschen, Rückfragen), `Look` (Farbwelt, Glas, Bewegung, fertige Abende).
- `App/Services`: `ShowEngine` (Regie und Vorrat), `Indexer`/`IndexCenter` (Analyse), `MeaningIndex` (CLIP und Vektoren), `SearchService`, `Muse` (tägliche Ideen), `OriginStore` (Herkunft aller Bilder), `PeopleStore`, `FilmMaker`, `AwayPlayer` (Film fürs Weiterlaufen ohne App), `Viewer` (Einzelbild, auch am Fernseher).
- `App/Views`: `Glass` (alles Glas läuft über `pane` und `glassButton`, nie `glassEffect` direkt), `AskViews`, `Stage` (Folien und Fernsehbild), `Transitions`, `PlayerView` (Steuerung und Fernbedienung), `WishView` (Momente aus Worten, Gesichter antippen), `Showcase`, `HomeView`, `SettingsView`.

## Stolperfallen

- Vision nur über die seriellen `VisionQueue`s. Im Hintergrund ist die GPU verboten.
- Neue Fälle in `CollageStyle`, `SlideTransition` oder `ShowSource`: alle `switch` ergänzen, Einstellungen migrieren, Test dazu. Übergänge müssen am Ende vollständig decken (`testTransitionsEndFullyCovered`).
- `repeatForever` mit `withAnimation` erfasst auch Größe und Lage. Für Dauerbewegungen `TimelineView` nehmen.
- iOS hält die Fernsehbühne an, sobald die App verlassen wird. Nur ein fertiger Film darf per AirPlay weiterlaufen.
- Dauerbewegung in der App nur bei „Volle Pracht“ (`Look.shared.motion`): Sie zwingt iOS, das Glas darüber ständig neu zu rechnen.
- Neue Übergänge mit `PaintedMask` müssen auch kurz vor Schluss (0,991) schon decken, das wird geprüft.
- `SearchParser` lässt sich unter Linux mit kleinen Attrappen für `Topic`, `Titled` und `Program` übersetzen und mit den Tests prüfen. Hilfsfunktionen, die ein `inout` bekommen, dürfen es nicht zusätzlich über eine Closure verändern (Absturz).
- Beschreibungssuche: sicher ab 0,045 über dem Neutralwert, unsicher ab 0,028.

## Stand

- **5.1.1** (Build 26 ausgeliefert, geprüft als Build 27 mit gleichem App-Code, alle 42 Tests bestanden, Herkunft 27 von 27): Die Herkunftsprüfung blieb im Simulator bei 22 von 27 stehen, Ursache unbekannt. Jetzt mit Höchstzeit je Bild und eigener Warteschlange, der Lauf verlangt „offen 0“.
- **5.1.0** (Build 25, alle 42 Tests bestanden): „Nur echte Kamerabilder“, fast gleiche Bilder nur einmal, besondere Folien ohne Wiederholungen (`composeSpecial`, `Spent`), neue Folie „Durch die Jahre“ in drei Gestalten (`YearsStage`), 4 Übergänge, 2 Stimmungen, 2 Fotoeffekte.
- **5.0.1**: Fächer bleibt im Bild, im Ring verdeckt kein Kreis den großen.
- **5.0.0** (Build 23, alle 40 Tests bestanden, Bilder angesehen): Glasstärke, Leistungsstufen, Platzhalter und Rückfragen, tägliche Ideen, neue Stile, Übergänge, Stimmungen und Abende, eigene Seite für das Fernsehbild.

- Offen: Die Folie „Kino“ hat absichtlich schwarze Balken oben und unten (seit 3.0). Das widerspricht der Vorgabe oben, der Besitzer ist gefragt.
- Im Simulator antworten einzelne `simctl`-Befehle manchmal nicht. Die Prüfung macht dann nach einer Höchstzeit weiter, das Bild der betroffenen Stelle kann fehlen oder die vorige Seite zeigen.

### Noch nicht am echten Gerät bestätigt

- Weiterlaufen ohne App auf einem echten Fernseher.
- Ob der gemeldete Animationsfehler im Feld von „Momente aus Worten“ mit 4.0.1 weg ist.
- Gesichter antippen mit echten Gesichtern (die Testbilder enthalten keine), Bildtexte der KI, große iCloud-Mediatheken, Klang der Musikstücke.
- Rückfrage „Wer ist deine Mama?“ mit echten Gesichtern, spürbare Leistung auf echten Geräten, alle neuen Fernseh-Einblendungen auf einem echten Fernseher.
