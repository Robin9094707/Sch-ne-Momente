# Schöne Momente

iOS-27-App, die aus den Fotos ausgewählter Menschen stundenlang Collagen erzeugt – auf dem iPhone, dem iPad oder per AirPlay randlos auf dem Fernseher.

## Funktionen

- **Vier Bereiche:** Heute, Personen, Entdecken (Themen, Orte, Jahre, Alben) und Einstellungen.
- **Steht nie still:** Vier Folien liegen auf Vorrat. Kommt aus iCloud nichts nach, entsteht sofort eine neue Collage aus bereits geladenen Bildern. Jede Vorbereitung hat eine Höchstzeit.
- **Weiterschauen:** Gesehene Fotos und die letzte Stelle bleiben gespeichert, wahlweise beginnt die Show von vorne.
- **Sechs Stile, zehn Übergänge,** Fotoeffekte, Tiefeneffekt, Licht, Staub und Filmkorn. Die Stimmung der Bilder führt Regie.
- **Filmmomente:** Apples `VideoAnalyzer` findet Höhepunkte in Videos, gezeigt werden nur kurze Ausschnitte.
- **Orte:** 3D-Kartenflug zu neuen Orten und kleine Karte im Bild.
- **KI-Texte auf dem Gerät:** Apple Intelligence oder Google Gemma 4 (LiteRT-LM, einmaliger Download von 2,5 GB), mit Namen oder „ihr“ und „euch“.
- **Fortschritt:** Die Analyse der Mediathek wird laufend gespeichert und kann mit dem Fortschrittsbalken von iOS im Hintergrund weiterlaufen.
- **Musik:** Sechs eigens erzeugte Stücke passend zur Stimmung, dazu eigene Dateien oder die Musik-App.

## IPA bauen

Jeder Push startet **Actions → IPA bauen**. Das unsignierte IPA liegt danach als Artefakt `SchoeneMomente-IPA` am Lauf. Es muss mit SideStore, AltStore, Sideloadly oder Ähnlichem signiert werden.

Lokal: `xcodegen generate`, dann `SchoeneMomente.xcodeproj` in Xcode 27 öffnen.

## Personenerkennung

1. `PHPerson` (nicht dokumentiert, deshalb nur für Sideloading): übernimmt die Personen aus Apple Fotos, falls iOS sie freigibt.
2. `MediaIntelligence.FaceGroupAnalyzer` (iOS 27): eigene Analyse auf dem Gerät. Der Fortschritt bleibt zwischen App-Starts erhalten.

## Datenschutz

Fotos und Gesichtsdaten verlassen das Gerät nicht. Netzwerkzugriffe: iCloud-Fotos, Apples Kartendienst für Ortsnamen (Koordinaten, abschaltbar) und der freiwillige Gemma-Download von Hugging Face.

## Fremdbestandteile

`Packages/LiteRTLM` enthält den Swift-Wrapper aus [google-ai-edge/LiteRT-LM](https://github.com/google-ai-edge/LiteRT-LM) (Apache-2.0). Musik und Icon entstehen mit `tools/compose.py` und `tools/icon.py`.
