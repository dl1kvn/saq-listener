const helpText = '''ABSTIMMEN
• Im Spektrum waagerecht wischen: verschiebt Oszillator (LO) und Durchlassbereich.
• Doppeltippen ins Spektrum: legt die Filtermitte auf diese Frequenz.
• Schrittknöpfe ±1 Hz, ±10 Hz, ±100 Hz, ±1 kHz.
• Lupe oben: zoomt den angezeigten Bereich (19 / 9,5 / 4,75 / 2,4 kHz breit).

FILTER
300 Hz (schmal), 1000 Hz (mittel) und 2400 Hz (breit). Die Filter 300 Hz und 1000 Hz liegen um eine Tonhöhe von 700 Hz (CW), das 2400-Hz-Filter um 1500 Hz. Empfangen wird das obere Seitenband (USB).

TUNE SAQ
Stellt den LO auf 16 500 Hz und wählt das 1000-Hz-Filter (SAQ 17,2 kHz bei 700 Hz Ton). Läuft der Empfang und ist ein Träger im Bereich 17,2 kHz ± 300 Hz deutlich sichtbar, wird das Filter genau auf ihn gesetzt – das gleicht Taktabweichungen der Soundkarte aus.

FREQUENZBEREICH
Die App tastet mit 48 kHz ab: Spektrum und Abstimmung reichen von 5 bis fast 24 kHz (mit 300-Hz-Filter bis 23,85 kHz, z. B. DHO38 auf 23,4 kHz). Wie weit hinauf das Gerät wirklich empfängt, hängt vom Eingang ab; manche filtern oberhalb von 20 kHz ab.

ÜBERSTEUERUNG
„Übersteuerung“ erscheint im Spektrum und oben als Hinweis, wenn das Eingangssignal bis etwa 1 dB an die Grenze kommt. Dann das Antennensignal abschwächen – die Verstärkung wirkt nur auf den Ausgang.

AUSGANGSVERSTÄRKUNG
Mit −/+ in 10-dB-Schritten (0 bis +50 dB). Die Lautstärke regelst du mit den Lautstärketasten des Geräts. Die Lautsprecher-Taste schaltet den Ausgang stumm. Das Spektrum läuft dabei weiter, praktisch gegen akustische Rückkopplung vom Lautsprecher ins Mikrofon.

AUDIO-EINGANG UND -AUSGANG
Über das Regler-Symbol oben wählst du das Gerät (eingebautes Mikrofon, Headset-Buchse, USB-Soundkarte) und die Signalverarbeitung. „Unbearbeitet“ schaltet, falls vom Gerät unterstützt, Rauschunterdrückung und automatische Pegelregelung ab.
Unter „Ausgang“ kannst du den Ton auf den Lautsprecher legen, obwohl die Antenne am Mikrofon-Kontakt der Klinke steckt. Der Ton läuft dann über die Wecker-Lautstärke (die Lautstärketasten stellen sie in der App ein). Unten im Dialog steht, über welches Gerät der Ton gerade läuft.
Wie die Antenne angeschlossen wird, zeigt „Antenne anschließen“ im Menü.

CW-DECODER UND WASSERFALL
Der Schalter „CW-Decoder“ lädt ein neuronales Netz (DeepCW), das das empfangene Morsesignal mitliest. Es folgt automatisch der stärksten Linie im Filter und schreibt etwa 2 Sekunden hinterher. Unter dem Spektrum läuft ein Wasserfall (abschaltbar im Menü). Ohne Antenne kannst du im Menü das Testsignal „VVV DE SAQ“ auf 17,2 kHz einschalten.

HELL UND DUNKEL
Sonne/Mond oben schaltet zwischen hellem und dunklem Design um.

HINTERGRUND-EMPFANG
Nach dem Start läuft der Empfang auch bei ausgeschaltetem Bildschirm oder in anderen Apps weiter. Eine Benachrichtigung zeigt die Frequenz. Mit „Stopp“ in der Benachrichtigung oder in der App beendest du den Empfang. Wenn das Gerät Apps im Hintergrund stoppt, nimm SAQ Listener in den Akku-Einstellungen von der Optimierung aus.

WARNUNG
Schließe niemals eine große Antenne, etwa einen Langdraht im Freien, ohne ausreichenden Schutz direkt an den Audioeingang an! Verwende mindestens einen Vorwiderstand und dahinter zwei antiparallele Dioden über dem Eingang. Die Benutzung erfolgt auf eigene Gefahr.''';

const aboutText = '''SAQ Listener – VLF-Empfänger für Android

made with Flutter by DL1KVN & Claude

Panorama-Empfänger für Längstwelle (5–24 kHz) mit Spektrum, Wasserfall und CW-Decoder, gedacht für SAQ Grimeton auf 17,2 kHz. Die Idee eines Soundkarten-Empfängers für SAQ geht auf SAQrx von Johan Bodin SM6LKM zurück – danke für die Inspiration.

CW-Decoder: DeepCW von e04 (github.com/e04/deepcw-engine), MIT-Lizenz, Copyright (c) 2026 e04. Laufzeit: ONNX Runtime (Microsoft, MIT-Lizenz). Oberfläche: Flutter (BSD-Lizenz).

SAQ Listener steht unter der MIT-Lizenz, Copyright (c) 2026 DL1KVN.

OHNE GEWÄHR
Die Software wird ohne jede Gewährleistung bereitgestellt, weder ausdrücklich noch stillschweigend, auch nicht für die Eignung für einen bestimmten Zweck. Die Autoren haften nicht für Schäden, die aus der Benutzung entstehen – auch nicht für Schäden an Geräten durch angeschlossene Antennen. Benutzung auf eigene Gefahr.''';
