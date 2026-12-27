# Schöne Momente

iOS-27-App, die aus den Fotos ausgewählter Menschen stundenlang Collagen erzeugt – auf dem iPhone, dem iPad oder per AirPlay randlos auf dem Fernseher.

## Funktionen

- **Fünf Bereiche:** Heute, Personen, Entdecken (Orte auf der Karte, Reisen, Themen, Jahre, Alben), Einstellungen und Suchen.
- **Suche in Alltagssprache:** „Strand mit Anna im Sommer 2021“ findet Menschen, Orte, Zeiten und Motive zusammen, jede Suche lässt sich als Show abspielen.
- **Momente aus Worten:** „Ich und mein Roller im Sommer“ genügt. „Ich und meine Mama am Strand, ganz ruhig, eine halbe Stunde“ versteht auch Beziehungen, Tempo und Dauer. Kennt die App jemanden noch nicht, bleibt ein Platzhalter, den man einmal ausfüllt. Ist die Beschreibung zu ungenau, fragt sie nach. Ein Bild-Text-Modell auf dem Gerät findet die Bilder, die Sammlung wächst von selbst mit und lernt aus Beispielen.
- **Für heute ausgedacht:** Täglich neue Shows aus den eigenen Menschen, Orten und Zeiten, jede vorher auf genügend Bilder geprüft.
- **Gesichter bleiben ganz:** Zuschnitte schneiden kein erkanntes Gesicht an. Passt es nicht, wird das Bild kleiner gezeigt.
- **Weiterlaufen ohne App:** Nebenher entsteht ein Film mit Musik, der per AirPlay übernimmt.
- **Wer ist das?** Zuletzt gezeigte Bilder öffnen, Gesicht antippen, ausblenden oder zurückholen.
- **Personen ausblenden:** Wer unter „Nie zeigen“ steht, taucht nirgends auf, auch nicht neben ausgewählten Menschen. Dazu „Sonst niemand im Bild“ und Suchen wie „Anna ohne Ben“.
- **Nur echte Bilder:** Wahlweise erscheinen überall nur Kamerabilder oder nur iPhone-Aufnahmen. Von fast gleichen Bildern kommt nur das schönste.
- **Stimmungen:** Großer Abend in sechs Kapiteln, Zu zweit, Sternennacht, Kinoabend, Kaminabend, Partymodus, Kunstgalerie, Quizabend und Zeitreise.
- **Fernbedienung bei AirPlay:** Vorschau der nächsten Folien, mit zwei Fingern auf dem Fernseher vergrößern, Einzelbilder, Reaktionen, Quiz. Einklappbar, während die Show weiterläuft.
- **Fernsehbild nach Wunsch:** Rahmen, Uhr mit Datum, Schrift, Platz und Hintergrund der Texte, Musiktitel, Fortschrittslinie, Helligkeit, Dauerstimmung wie Sternschnuppen, Ruhebild und eigene Begrüßung, alles mit Vorschau.
- **Glas und Leistung einstellbar:** Liquid Glass stufenlos von aus bis kristallklar, dazu Sparsam, Ausgewogen oder Volle Pracht.
- **Besondere Folien:** Vorspann, Zwischentitel, „Damals und heute“, Bilderquiz, Bilderrätsel, Eure Geschichte in Zahlen, bewegte Live-Fotos.
- **Film erstellen:** Aus jeder Sammlung entsteht ein Video in Full HD mit Musik.
- **Dazu:** Zahlen zur Mediathek, acht Farbwelten, Erinnerung an diesen Tag, Kurzbefehle, Steuerung über Sperrbildschirm und Kopfhörer.
- **Steht nie still, wird nie dunkel:** Die nächste Folie wird fertig unter der laufenden aufgebaut, bevor sie erscheint. Vier Folien liegen auf Vorrat. Kommt aus iCloud nichts nach, entsteht sofort eine neue Collage aus bereits geladenen Bildern. Jede Vorbereitung hat eine Höchstzeit.
- **Weiterschauen:** Gesehene Fotos und die letzte Stelle bleiben gespeichert, wahlweise beginnt die Show von vorne.
- **16 Stile, 36 Übergänge, 16 Fotoeffekte, 17 bewegte Stimmungen** und Tiefeneffekt. Die Stimmung der Bilder führt Regie.
- **Filmmomente:** Apples `VideoAnalyzer` findet Höhepunkte in Videos, gezeigt werden nur kurze Ausschnitte.
- **Orte:** 3D-Kartenflug zu neuen Orten und kleine Karte im Bild.
- **KI-Texte auf dem Gerät:** Apple Intelligence oder Google Gemma 4 (LiteRT-LM, einmaliger Download von 2,5 GB), mit Namen oder „ihr“ und „euch“. Nennt ein Text etwas, das auf den Bildern nicht erkannt wurde, wird er verworfen.
- **Fortschritt:** Die Analyse der Mediathek wird laufend gespeichert und kann mit dem Fortschrittsbalken von iOS im Hintergrund weiterlaufen.
- **Musik:** 18 eigens erzeugte Stücke passend zur Stimmung, dazu eigene Dateien oder die Musik-App.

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

## Modelle

Die Beschreibungssuche nutzt [CLIP ViT-B/32](https://huggingface.co/openai/clip-vit-base-patch32) (MIT) und [clip-ViT-B-32-multilingual-v1](https://huggingface.co/sentence-transformers/clip-ViT-B-32-multilingual-v1) (Apache 2.0). `tools/clip.py` wandelt beide beim Bauen in Core ML um.
