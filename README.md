# SAQ Listener

VLF-Empfänger für Android (5–24 kHz), gedacht für die Längstwellen-Station
**SAQ Grimeton (17,2 kHz)**. Made with Flutter by DL1KVN & Claude.

<p>
  <img src="screens/dunkel.png" width="360" alt="Dunkles Design">
  <img src="screens/hell.png" width="360" alt="Helles Design">
</p>

## Funktionen

- Eigene Signalverarbeitung bei 48 kHz: komplexer Mischer, Dezimation auf 12 kHz,
  komplexe Bandpässe 300 / 1000 / 2400 Hz (Kaiser-Fenster, oberes Seitenband, > 110 dB
  Spiegelunterdrückung), Interpolation zurück auf 48 kHz
- Spektrum 5–24 kHz und Wasserfall, Abstimmen per Wischen, Doppeltipp und Schrittknöpfen
- „Tune SAQ“ sucht den SAQ-Träger um 17,2 kHz und stimmt genau darauf ab
- KI-CW-Decoder **DeepCW** (ONNX), folgt automatisch der Tonhöhe
- Hintergrund-Empfang als Foreground-Service mit Benachrichtigung
- Eingang und Ausgang wählbar und gespeichert (Mikrofon, Headset-Klinke, USB-Soundkarte;
  Lautsprecher auch bei gestecktem Kabel)
- Helles und dunkles Design, Info-Seite zum Antennenanschluss (offline)
- Eingebautes Testsignal „VVV DE SAQ“ auf 17,2 kHz

## Aufbau

| Pfad | Inhalt |
|---|---|
| `lib/` | Flutter-Oberfläche (Spektrum, Wasserfall, Decoder, Splash, Theme) |
| `android/app/src/main/kotlin/` | Audio-Engine, DSP (`SaqDsp.kt`), Service, Decoder-Anbindung, Info-Seite |
| `android/app/src/main/cpp/` | DeepCW (`cw_deep.cpp`) und JNI-Brücke |
| `android/app/src/main/assets/` | ONNX-Modelle des Decoders, Antennen-Seite |
| `docs/` | Anschlussskizze für Antennen (Langdraht, Loop, Ferrit, Erdantenne) |
| `test_signals/` | Test-WAVs mit 17,2 kHz (Träger und Morse) |

## Bauen

```
flutter build apk --release --split-per-abi
```

Beim ersten Build lädt CMake das `onnxruntime-android`-AAR (1.20.0) für die Header.
DSP-Tests: `cd android && ./gradlew :app:testDebugUnitTest`

## Lizenz

MIT, siehe [LICENSE](LICENSE). Ohne Gewähr.

Fremdkomponenten: DeepCW (MIT, Copyright (c) 2026 e04, github.com/e04/deepcw-engine),
ONNX Runtime (MIT, Microsoft), Flutter (BSD).

Die Idee eines Soundkarten-Empfängers für SAQ stammt von *SAQrx* von Johan Bodin SM6LKM.
