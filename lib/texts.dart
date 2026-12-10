import 'package:flutter/foundation.dart';

const helpText = '''ABSTIMMEN
• Im Spektrum waagerecht wischen: verschiebt Oszillator (LO) und Durchlassbereich.
• Doppeltippen ins Spektrum: legt die Filtermitte auf diese Frequenz.
• Schrittknöpfe ±1 Hz, ±10 Hz, ±100 Hz, ±1 kHz.
• Lupe im Spektrum: zoomt den angezeigten Bereich (19 / 9,5 / 4,75 / 2,4 kHz breit).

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
Der Schalter „CW-Decoder“ lädt ein neuronales Netz (DeepCW), das das empfangene Morsesignal mitliest. Es folgt automatisch der stärksten Linie im Filter und schreibt etwa 1,5 Sekunden hinterher. Unter dem Spektrum läuft ein Wasserfall (abschaltbar im Menü). Ohne Antenne kannst du im Menü das Testsignal „VVV DE SAQ“ auf 17,2 kHz einschalten.

SPRACHE, HELL UND DUNKEL
EN | DE oben schaltet die Sprache um, Sonne/Mond zwischen hellem und dunklem Design.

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

const helpTextEn = '''TUNING
• Swipe horizontally in the spectrum: moves the oscillator (LO) and the passband.
• Double-tap the spectrum: puts the filter centre on that frequency.
• Step buttons ±1 Hz, ±10 Hz, ±100 Hz, ±1 kHz.
• Magnifier in the spectrum: zooms the displayed range (19 / 9.5 / 4.75 / 2.4 kHz wide).

FILTERS
300 Hz (narrow), 1000 Hz (medium) and 2400 Hz (wide). The 300 Hz and 1000 Hz filters are centred on a 700 Hz tone (CW), the 2400 Hz filter on 1500 Hz. The receiver uses the upper sideband (USB).

TUNE SAQ
Sets the LO to 16 500 Hz and selects the 1000 Hz filter (SAQ 17.2 kHz at a 700 Hz tone). If reception is running and a carrier is clearly visible within 17.2 kHz ± 300 Hz, the filter is placed exactly on it – this compensates for sound-card clock errors.

FREQUENCY RANGE
The app samples at 48 kHz: spectrum and tuning cover 5 to almost 24 kHz (up to 23.85 kHz with the 300 Hz filter, e.g. DHO38 on 23.4 kHz). How high your device really receives depends on its input; some filter above 20 kHz.

OVERLOAD
"Overload" appears in the spectrum and at the top when the input comes within about 1 dB of full scale. Attenuate the antenna signal then – the gain only acts on the output.

OUTPUT GAIN
−/+ in 10 dB steps (0 to +50 dB). Set the volume with the device's volume keys. The speaker button mutes the output. The spectrum keeps running, handy against acoustic feedback from the speaker into the microphone.

AUDIO INPUT AND OUTPUT
The slider icon at the top selects the device (built-in microphone, headset jack, USB sound card) and the signal processing. "Unprocessed" switches off noise suppression and automatic gain control, if the device supports it.
Under "Output" you can route the sound to the speaker even though the antenna is plugged into the microphone contact of the jack. The sound then uses the alarm volume (the volume keys set it inside the app). The bottom of the dialog shows which device is currently playing.
How to connect an antenna is shown under "Connecting an antenna" in the menu.

CW DECODER AND WATERFALL
The "CW decoder" switch loads a neural network (DeepCW) that copies the received Morse signal. It automatically follows the strongest line in the filter and lags about 1.5 seconds behind. Below the spectrum runs a waterfall (can be switched off in the menu). Without an antenna you can switch on the test signal "VVV DE SAQ" on 17.2 kHz in the menu.

LANGUAGE, LIGHT AND DARK
EN | DE at the top switches the language, sun/moon switches between the light and dark design.

BACKGROUND RECEPTION
After starting, reception continues with the screen off or in other apps. A notification shows the frequency. "Stop" in the notification or in the app ends reception. If your device stops apps in the background, exclude SAQ Listener from battery optimisation.

WARNING
Never connect a large antenna, such as an outdoor long wire, directly to the audio input without adequate protection! Use at least a series resistor followed by two anti-parallel diodes across the input. Use at your own risk.''';

const aboutTextEn = '''SAQ Listener – VLF receiver for Android

made with Flutter by DL1KVN & Claude

Panoramic receiver for very low frequencies (5–24 kHz) with spectrum, waterfall and CW decoder, made for SAQ Grimeton on 17.2 kHz. The idea of a sound-card receiver for SAQ goes back to SAQrx by Johan Bodin SM6LKM – thanks for the inspiration.

CW decoder: DeepCW by e04 (github.com/e04/deepcw-engine), MIT License, Copyright (c) 2026 e04. Runtime: ONNX Runtime (Microsoft, MIT License). User interface: Flutter (BSD License).

SAQ Listener is released under the MIT License, Copyright (c) 2026 DL1KVN.

NO WARRANTY
The software is provided "as is", without warranty of any kind, express or implied, including fitness for a particular purpose. The authors are not liable for any damage arising from its use – including damage to devices caused by connected antennas. Use at your own risk.''';

// ---- Windows: the same texts with the Android-only sections replaced ----

/// Help text for the current platform and language.
String helpFor(bool de) {
  final text = de ? helpText : helpTextEn;
  if (defaultTargetPlatform != TargetPlatform.windows) return text;
  return _replaceSections(text, de ? _helpWinDe : _helpWinEn);
}

/// About text for the current platform and language.
String aboutFor(bool de) {
  final text = de ? aboutText : aboutTextEn;
  if (defaultTargetPlatform != TargetPlatform.windows) return text;
  return text
      .replaceFirst('VLF-Empfänger für Android', 'VLF-Empfänger für Windows')
      .replaceFirst('VLF receiver for Android', 'VLF receiver for Windows');
}

/// Replaces sections (blocks separated by a blank line) by their heading,
/// the first line of the block; a null body drops the section.
String _replaceSections(String text, Map<String, String?> sections) {
  final out = <String>[];
  for (final block in text.split('\n\n')) {
    final heading = block.split('\n').first;
    if (!sections.containsKey(heading)) {
      out.add(block);
    } else if (sections[heading] != null) {
      out.add('$heading\n${sections[heading]}');
    }
  }
  return out.join('\n\n');
}

const _helpWinDe = <String, String?>{
  'AUSGANGSVERSTÄRKUNG': 'Mit −/+ in 10-dB-Schritten (0 bis +50 dB). Die Lautstärke regelst du in Windows. Die Lautsprecher-Taste schaltet den Ausgang stumm. Das Spektrum läuft dabei weiter, praktisch gegen akustische Rückkopplung vom Lautsprecher ins Mikrofon.',
  'AUDIO-EINGANG UND -AUSGANG':
      'Über das Regler-Symbol oben wählst du den Eingang (Mikrofon- oder Line-Eingang, USB-Soundkarte) und die Signalverarbeitung. „Unbearbeitet“ schaltet, falls vom Gerät unterstützt, die Windows-Effekte wie Rauschunterdrückung und automatische Pegelregelung ab. Prüfe außerdem in den Windows-Soundeinstellungen, dass für den Eingang keine Verbesserungen aktiv sind.\n'
      'Der Ton läuft über das Standard-Ausgabegerät von Windows; unten im Dialog steht, welches das gerade ist.\n'
      'Wie die Antenne angeschlossen wird, zeigt „Antenne anschließen“ im Menü.',
  'HINTERGRUND-EMPFANG': 'Der Empfang läuft weiter, wenn das Fenster minimiert ist oder du in anderen Programmen arbeitest. Er endet mit „Stopp“ oder beim Schließen des Fensters.',
};

const _helpWinEn = <String, String?>{
  'OUTPUT GAIN': '−/+ in 10 dB steps (0 to +50 dB). Set the volume in Windows. The speaker button mutes the output. The spectrum keeps running, handy against acoustic feedback from the speaker into the microphone.',
  'AUDIO INPUT AND OUTPUT':
      'The slider icon at the top selects the input (microphone or line input, USB sound card) and the signal processing. "Unprocessed" switches off the Windows effects such as noise suppression and automatic gain control, if the device supports it. Also check in the Windows sound settings that no enhancements are active for the input.\n'
      'The sound plays on the Windows default output device; the bottom of the dialog shows which one that is.\n'
      'How to connect an antenna is shown under "Connecting an antenna" in the menu.',
  'BACKGROUND RECEPTION': 'Reception continues while the window is minimised or you work in other programs. It ends with "Stop" or when the window is closed.',
};
