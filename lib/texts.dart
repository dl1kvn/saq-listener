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
EN | DE | SV oben schaltet die Sprache um, Sonne/Mond zwischen hellem und dunklem Design.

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
EN | DE | SV at the top switches the language, sun/moon switches between the light and dark design.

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

// ---- Windows, Linux, browser: the same texts with the Android-only sections replaced ----

/// Picks the German, Swedish or English variant for [lang].
T _pick<T>(String lang, T de, T en, T sv) => switch (lang) {
      'de' => de,
      'sv' => sv,
      _ => en,
    };

/// Help text for the current platform and language ('en', 'de' or 'sv').
String helpFor(String lang) {
  final text = _pick(lang, helpText, helpTextEn, helpTextSv);
  if (kIsWeb) return _replaceSections(text, _pick(lang, _helpWebDe, _helpWebEn, _helpWebSv));
  return switch (defaultTargetPlatform) {
    TargetPlatform.windows => _replaceSections(text, _pick(lang, _helpWinDe, _helpWinEn, _helpWinSv)),
    TargetPlatform.linux => _replaceSections(text, _pick(lang, _helpLinuxDe, _helpLinuxEn, _helpLinuxSv)),
    _ => text,
  };
}

/// About text for the current platform and language ('en', 'de' or 'sv').
String aboutFor(String lang) {
  final text = _pick(lang, aboutText, aboutTextEn, aboutTextSv);
  final platform = kIsWeb ? 'Browser' : switch (defaultTargetPlatform) {
    TargetPlatform.windows => 'Windows',
    TargetPlatform.linux => 'Linux',
    _ => null,
  };
  if (platform == null) return text;
  return text
      .replaceFirst('VLF-Empfänger für Android', kIsWeb ? 'VLF-Empfänger im Browser' : 'VLF-Empfänger für $platform')
      .replaceFirst('VLF receiver for Android', kIsWeb ? 'VLF receiver in the browser' : 'VLF receiver for $platform')
      .replaceFirst('VLF-mottagare för Android', kIsWeb ? 'VLF-mottagare i webbläsaren' : 'VLF-mottagare för $platform');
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

// ---- Linux: like Windows, with PulseAudio/PipeWire instead of WASAPI ----

const _helpLinuxDe = <String, String?>{
  'AUSGANGSVERSTÄRKUNG': 'Mit −/+ in 10-dB-Schritten (0 bis +50 dB). Die Lautstärke regelst du in den Toneinstellungen des Systems. Die Lautsprecher-Taste schaltet den Ausgang stumm. Das Spektrum läuft dabei weiter, praktisch gegen akustische Rückkopplung vom Lautsprecher ins Mikrofon.',
  'AUDIO-EINGANG UND -AUSGANG':
      'Über das Regler-Symbol oben wählst du den Eingang (Mikrofon- oder Line-Eingang, USB-Soundkarte). Der Ton kommt über PulseAudio bzw. PipeWire und wird dabei nicht bearbeitet. Ist in deinem System eine Rauschunterdrückung oder Echo-Unterdrückung (z. B. module-echo-cancel, EasyEffects) aktiv, wähle den Eingang ohne diesen Filter. Stelle den Eingangspegel in den Toneinstellungen auf etwa 100 % und schalte eine eventuelle Mikrofonverstärkung (Boost) ab.\n'
      'Der Ton läuft über das Standard-Ausgabegerät; unten im Dialog steht, welches das gerade ist.\n'
      'Wie die Antenne angeschlossen wird, zeigt „Antenne anschließen“ im Menü.',
  'HINTERGRUND-EMPFANG': 'Der Empfang läuft weiter, wenn das Fenster minimiert ist oder du in anderen Programmen arbeitest. Er endet mit „Stopp“ oder beim Schließen des Fensters.',
};

const _helpLinuxEn = <String, String?>{
  'OUTPUT GAIN': '−/+ in 10 dB steps (0 to +50 dB). Set the volume in the system sound settings. The speaker button mutes the output. The spectrum keeps running, handy against acoustic feedback from the speaker into the microphone.',
  'AUDIO INPUT AND OUTPUT':
      'The slider icon at the top selects the input (microphone or line input, USB sound card). The sound comes through PulseAudio or PipeWire without any processing. If your system runs noise or echo suppression (e.g. module-echo-cancel, EasyEffects), choose the input without that filter. Set the input level to about 100 % in the sound settings and switch off any microphone boost.\n'
      'The sound plays on the default output device; the bottom of the dialog shows which one that is.\n'
      'How to connect an antenna is shown under "Connecting an antenna" in the menu.',
  'BACKGROUND RECEPTION': 'Reception continues while the window is minimised or you work in other programs. It ends with "Stop" or when the window is closed.',
};

// ---- Browser: microphone via the browser, decoder loaded on first use ----

const _helpWebDe = <String, String?>{
  'AUSGANGSVERSTÄRKUNG': 'Mit −/+ in 10-dB-Schritten (0 bis +50 dB). Die Lautstärke regelst du am Rechner. Die Lautsprecher-Taste schaltet den Ausgang stumm. Das Spektrum läuft dabei weiter, praktisch gegen akustische Rückkopplung vom Lautsprecher ins Mikrofon.',
  'AUDIO-EINGANG UND -AUSGANG':
      'Beim ersten Start fragt der Browser, ob die Seite das Mikrofon benutzen darf: erlauben. Über das Regler-Symbol oben wählst du den Eingang (Mikrofon- oder Line-Eingang, USB-Soundkarte). Rauschunterdrückung, Echo-Unterdrückung und automatische Pegelregelung des Browsers werden abgeschaltet. Der Eingang sollte mit 48 kHz laufen; am zuverlässigsten klappt das in Chrome oder Edge. Prüfe außerdem in den Toneinstellungen des Systems, dass für den Eingang keine Verbesserungen aktiv sind.\n'
      'Der Ton läuft über das Standard-Ausgabegerät.\n'
      'Wie die Antenne angeschlossen wird, zeigt „Antenne anschließen“ im Menü.',
  'CW-DECODER UND WASSERFALL': 'Der Schalter „CW-Decoder“ lädt ein neuronales Netz (DeepCW), das das empfangene Morsesignal mitliest. Es folgt automatisch der stärksten Linie im Filter und schreibt etwa 1,5 Sekunden hinterher. Beim ersten Einschalten lädt der Browser das Netz und ONNX Runtime (zusammen etwa 26 MB), das dauert je nach Verbindung einige Sekunden; danach kommt es meist aus dem Browser-Cache. Auf langsamen Rechnern kann der Decoder nicht mithalten und überspringt dann Stücke. Unter dem Spektrum läuft ein Wasserfall (abschaltbar im Menü). Ohne Antenne kannst du im Menü das Testsignal „VVV DE SAQ“ auf 17,2 kHz einschalten.',
  'HINTERGRUND-EMPFANG': 'Der Empfang läuft weiter, solange der Tab offen ist, auch im Hintergrund. Er endet mit „Stopp“ oder beim Schließen des Tabs. Auf Smartphones beenden manche Browser den Ton, wenn der Bildschirm ausgeht: dafür gibt es die Android-App.',
};

const _helpWebEn = <String, String?>{
  'OUTPUT GAIN': '−/+ in 10 dB steps (0 to +50 dB). Set the volume on your computer. The speaker button mutes the output. The spectrum keeps running, handy against acoustic feedback from the speaker into the microphone.',
  'AUDIO INPUT AND OUTPUT':
      'On the first start the browser asks whether the page may use the microphone: allow it. The slider icon at the top selects the input (microphone or line input, USB sound card). The browser\'s noise suppression, echo cancellation and automatic gain control are switched off. The input should run at 48 kHz; this works most reliably in Chrome or Edge. Also check in the system sound settings that no enhancements are active for the input.\n'
      'The sound plays on the default output device.\n'
      'How to connect an antenna is shown under "Connecting an antenna" in the menu.',
  'CW DECODER AND WATERFALL': 'The "CW decoder" switch loads a neural network (DeepCW) that copies the received Morse signal. It automatically follows the strongest line in the filter and lags about 1.5 seconds behind. The first time you switch it on, the browser downloads the network and ONNX Runtime (about 26 MB together), which takes a few seconds depending on the connection; after that it usually comes from the browser cache. On slow computers the decoder may not keep up and then skips parts. Below the spectrum runs a waterfall (can be switched off in the menu). Without an antenna you can switch on the test signal "VVV DE SAQ" on 17.2 kHz in the menu.',
  'BACKGROUND RECEPTION': 'Reception continues while the tab is open, also in the background. It ends with "Stop" or when the tab is closed. On phones some browsers stop the sound when the screen turns off: use the Android app for that.',
};

// ---- Swedish (svenska) ----

const helpTextSv = '''STÄMMA AV
• Svep vågrätt i spektrumet: flyttar oscillatorn (LO) och passbandet.
• Dubbeltryck i spektrumet: lägger filtrets mitt på den frekvensen.
• Stegknappar ±1 Hz, ±10 Hz, ±100 Hz, ±1 kHz.
• Förstoringsglaset i spektrumet: zoomar det visade området (19 / 9,5 / 4,75 / 2,4 kHz brett).

FILTER
300 Hz (smalt), 1000 Hz (medel) och 2400 Hz (brett). Filtren på 300 Hz och 1000 Hz ligger kring en ton på 700 Hz (CW), 2400-Hz-filtret kring 1500 Hz. Mottagaren använder övre sidbandet (USB).

TUNE SAQ
Ställer LO på 16 500 Hz och väljer 1000-Hz-filtret (SAQ 17,2 kHz ger en ton på 700 Hz). Om mottagningen är igång och en bärvåg syns tydligt inom 17,2 kHz ± 300 Hz läggs filtret exakt på den – det kompenserar för klockavvikelser i ljudkortet.

FREKVENSOMRÅDE
Appen samplar med 48 kHz: spektrum och avstämning täcker 5 till nästan 24 kHz (upp till 23,85 kHz med 300-Hz-filtret, t.ex. DHO38 på 23,4 kHz). Hur högt enheten verkligen tar emot beror på ingången; vissa filtrerar bort allt över 20 kHz.

ÖVERSTYRNING
”Överstyrning” visas i spektrumet och upptill när insignalen kommer inom ungefär 1 dB från fullt utslag. Dämpa då antennsignalen – förstärkningen påverkar bara utgången.

UTGÅNGSFÖRSTÄRKNING
−/+ i steg om 10 dB (0 till +50 dB). Volymen ställer du med enhetens volymknappar. Högtalarknappen stänger av ljudet. Spektrumet fortsätter att gå, praktiskt mot akustisk rundgång från högtalaren till mikrofonen.

LJUDINGÅNG OCH LJUDUTGÅNG
Med reglagesymbolen upptill väljer du enhet (inbyggd mikrofon, headsetuttag, USB-ljudkort) och signalbehandling. ”Obehandlad” stänger av brusreducering och automatisk nivåreglering, om enheten stöder det.
Under ”Utgång” kan du skicka ljudet till högtalaren trots att antennen sitter i uttagets mikrofonkontakt. Ljudet använder då alarmvolymen (volymknapparna ställer in den i appen). Längst ner i dialogen står vilken enhet ljudet spelas på just nu.
Hur antennen ansluts visas under ”Ansluta en antenn” i menyn.

CW-AVKODARE OCH VATTENFALL
Brytaren ”CW-avkodare” laddar ett neuralt nätverk (DeepCW) som läser den mottagna morsesignalen. Det följer automatiskt den starkaste linjen i filtret och ligger ungefär 1,5 sekunder efter. Under spektrumet visas ett vattenfall (kan stängas av i menyn). Utan antenn kan du slå på testsignalen ”VVV DE SAQ” på 17,2 kHz i menyn.

SPRÅK, LJUST OCH MÖRKT
EN | DE | SV upptill byter språk, sol/måne växlar mellan ljus och mörk design.

MOTTAGNING I BAKGRUNDEN
Efter start fortsätter mottagningen med skärmen avstängd eller i andra appar. En avisering visar frekvensen. ”Stopp” i aviseringen eller i appen avslutar mottagningen. Om enheten stoppar appar i bakgrunden, undanta SAQ Listener från batterioptimeringen.

VARNING
Anslut aldrig en stor antenn, till exempel en långtråd utomhus, direkt till ljudingången utan tillräckligt skydd! Använd åtminstone ett seriemotstånd följt av två antiparallella dioder över ingången. Användning sker på egen risk.''';

const aboutTextSv = '''SAQ Listener – VLF-mottagare för Android

made with Flutter by DL1KVN & Claude

Panoramamottagare för längstvåg (5–24 kHz) med spektrum, vattenfall och CW-avkodare, gjord för SAQ Grimeton på 17,2 kHz. Idén till en ljudkortsmottagare för SAQ kommer från SAQrx av Johan Bodin SM6LKM – tack för inspirationen.

CW-avkodare: DeepCW av e04 (github.com/e04/deepcw-engine), MIT-licens, Copyright (c) 2026 e04. Körmiljö: ONNX Runtime (Microsoft, MIT-licens). Användargränssnitt: Flutter (BSD-licens).

SAQ Listener är licensierad under MIT-licensen, Copyright (c) 2026 DL1KVN.

INGEN GARANTI
Programvaran tillhandahålls i befintligt skick, utan garantier av något slag, vare sig uttryckliga eller underförstådda, inklusive lämplighet för ett visst ändamål. Upphovsmännen ansvarar inte för skador som uppstår vid användningen – inte heller för skador på enheter orsakade av anslutna antenner. Användning sker på egen risk.''';

const _helpWinSv = <String, String?>{
  'UTGÅNGSFÖRSTÄRKNING': '−/+ i steg om 10 dB (0 till +50 dB). Volymen ställer du i Windows. Högtalarknappen stänger av ljudet. Spektrumet fortsätter att gå, praktiskt mot akustisk rundgång från högtalaren till mikrofonen.',
  'LJUDINGÅNG OCH LJUDUTGÅNG':
      'Med reglagesymbolen upptill väljer du ingång (mikrofon- eller linjeingång, USB-ljudkort) och signalbehandling. ”Obehandlad” stänger av Windows-effekter som brusreducering och automatisk nivåreglering, om enheten stöder det. Kontrollera dessutom i ljudinställningarna i Windows att inga förbättringar är aktiva för ingången.\n'
      'Ljudet spelas på standardenheten för uppspelning i Windows; längst ner i dialogen står vilken det är.\n'
      'Hur antennen ansluts visas under ”Ansluta en antenn” i menyn.',
  'MOTTAGNING I BAKGRUNDEN': 'Mottagningen fortsätter när fönstret är minimerat eller du arbetar i andra program. Den avslutas med ”Stopp” eller när fönstret stängs.',
};

const _helpLinuxSv = <String, String?>{
  'UTGÅNGSFÖRSTÄRKNING': '−/+ i steg om 10 dB (0 till +50 dB). Volymen ställer du i systemets ljudinställningar. Högtalarknappen stänger av ljudet. Spektrumet fortsätter att gå, praktiskt mot akustisk rundgång från högtalaren till mikrofonen.',
  'LJUDINGÅNG OCH LJUDUTGÅNG':
      'Med reglagesymbolen upptill väljer du ingång (mikrofon- eller linjeingång, USB-ljudkort). Ljudet kommer via PulseAudio eller PipeWire och behandlas inte. Om systemet kör brus- eller ekoreducering (t.ex. module-echo-cancel, EasyEffects), välj ingången utan det filtret. Ställ ingångsnivån på ungefär 100 % i ljudinställningarna och stäng av eventuell mikrofonförstärkning (boost).\n'
      'Ljudet spelas på standardenheten för uppspelning; längst ner i dialogen står vilken det är.\n'
      'Hur antennen ansluts visas under ”Ansluta en antenn” i menyn.',
  'MOTTAGNING I BAKGRUNDEN': 'Mottagningen fortsätter när fönstret är minimerat eller du arbetar i andra program. Den avslutas med ”Stopp” eller när fönstret stängs.',
};

const _helpWebSv = <String, String?>{
  'UTGÅNGSFÖRSTÄRKNING': '−/+ i steg om 10 dB (0 till +50 dB). Volymen ställer du på datorn. Högtalarknappen stänger av ljudet. Spektrumet fortsätter att gå, praktiskt mot akustisk rundgång från högtalaren till mikrofonen.',
  'LJUDINGÅNG OCH LJUDUTGÅNG':
      'Vid första starten frågar webbläsaren om sidan får använda mikrofonen: tillåt det. Med reglagesymbolen upptill väljer du ingång (mikrofon- eller linjeingång, USB-ljudkort). Webbläsarens brusreducering, ekoreducering och automatiska nivåreglering stängs av. Ingången bör köra med 48 kHz; det fungerar säkrast i Chrome eller Edge. Kontrollera dessutom i systemets ljudinställningar att inga förbättringar är aktiva för ingången.\n'
      'Ljudet spelas på standardenheten för uppspelning.\n'
      'Hur antennen ansluts visas under ”Ansluta en antenn” i menyn.',
  'CW-AVKODARE OCH VATTENFALL': 'Brytaren ”CW-avkodare” laddar ett neuralt nätverk (DeepCW) som läser den mottagna morsesignalen. Det följer automatiskt den starkaste linjen i filtret och ligger ungefär 1,5 sekunder efter. Första gången du slår på den laddar webbläsaren ner nätverket och ONNX Runtime (tillsammans cirka 26 MB), vilket tar några sekunder beroende på anslutningen; sedan kommer det oftast från webbläsarens cache. På långsamma datorer kan avkodaren inte hänga med och hoppar då över delar. Under spektrumet visas ett vattenfall (kan stängas av i menyn). Utan antenn kan du slå på testsignalen ”VVV DE SAQ” på 17,2 kHz i menyn.',
  'MOTTAGNING I BAKGRUNDEN': 'Mottagningen fortsätter så länge fliken är öppen, även i bakgrunden. Den avslutas med ”Stopp” eller när fliken stängs. På mobiler stänger vissa webbläsare av ljudet när skärmen släcks: använd då Android-appen.',
};
