# Schöne Momente

iOS-27-App, die aus den Fotos ausgewählter Menschen stundenlang Collagen erzeugt – auf dem iPhone, dem iPad oder per AirPlay randlos auf dem Fernseher.

## Funktionen

- **Gesichter wählen:** Eine oder mehrere Personen antippen, wahlweise alle Fotos oder nur gemeinsame. Alternativ alle Fotos, Favoriten, ein Album oder eine eigene Auswahl.
- **Schneller Start aus iCloud:** Geladen wird nur die Größe, die der Bildschirm braucht. Zwei Collagen werden immer im Voraus vorbereitet.
- **Vier Stile:** Mosaik, großes Bild, Fotoabzüge und Magazin. Die Aufteilung wird für jede Bildschirmform berechnet und schont Gesichter.
- **Bildinfos:** Ort, Datum, „vor 3 Jahren“ und Kameradaten.
- **KI-Texte auf dem Gerät:** Apple Intelligence oder Google Gemma 4 (LiteRT-LM, einmaliger Download von 2,5 GB).
- **Musik:** Sechs eigens erzeugte Stücke, passend zur Bildstimmung ausgewählt, dazu eigene Dateien oder die Musik-App.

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
