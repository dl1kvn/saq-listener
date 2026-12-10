# SAQ Listener

Sound-card VLF receiver for Android and Windows (5–24 kHz), made for the very-low-frequency station
**SAQ Grimeton (17.2 kHz)**. Made with Flutter by DL1KVN & Claude.

> **This is a sound-card receiver.** Your phone or PC has no radio hardware for VLF:
> SAQ Listener digitises the antenna signal through the **audio input** (headset jack,
> microphone/line input or USB sound card) at 48 kHz and does all the radio work in software.
> Without an antenna connected to the audio input through a small protection circuit, it
> receives nothing. The built-in microphone does not pick up radio signals.
> Please read the [requirements](#requirements-sound-card-receiver) and build one of the
> [antenna circuits](https://dl1kvn.github.io/saq-listener/antenna-connection_en.html) first.

## Download

**[⬇ Download SAQ Listener for Android (APK)](https://github.com/dl1kvn/saq-listener/releases/latest/download/saq-listener.apk)**
– one file for all devices, Android 7.0 or newer. Open it on the phone and allow installation from this source.

**[⬇ Download SAQ Listener for Windows (setup)](https://github.com/dl1kvn/saq-listener/releases/latest/download/saq-listener-windows-setup.exe)**
– Windows 10/11, 64 bit, no admin rights needed. The setup is not code-signed: if SmartScreen
warns, click "More info" → "Run anyway".

All versions, smaller per-device APKs and release notes: [Releases](https://github.com/dl1kvn/saq-listener/releases)

<p>
  <img src="screens/dark.png" width="360" alt="Dark design">
  <img src="screens/light.png" width="360" alt="Light design">
</p>

English and German UI (switch EN/DE in the app, English is the default).
Deutsche Oberfläche: in der App oben auf „EN“ tippen.

## Requirements (sound-card receiver)

SAQ transmits on 17.2 kHz, i.e. inside the audio range. Any audio input that samples at
48 kHz can in principle "hear" it, provided an antenna is connected and the input passes
signals up to about 20 kHz. What you need:

1. **An antenna on the audio input.** Long wire (5–30 m), tuned loop, ferrite rod or earth
   antenna. Schematics, part values, tuning and plug pinout:
   **[Antenna connection – circuits (English)](https://dl1kvn.github.io/saq-listener/antenna-connection_en.html)**
   · **[Antennenanschluss – Schaltungen (Deutsch)](https://dl1kvn.github.io/saq-listener/anschluss-antenne.html)**
   (source files in [`docs/`](docs/); the same pages are built into the app under
   "Connecting an antenna" in the menu).
2. **The protection and matching circuit.** Never connect a wire antenna directly to the
   jack. A series resistor and two antiparallel diodes clamp static charges and strong signals
   to about ±0.6 V, a capacitor blocks the microphone bias voltage, and on a phone a 2.2 kΩ
   resistor makes the device detect a headset, so that it switches from the built-in microphone
   to the jack.
3. **A suitable input.**
   - *Android:* 3.5 mm headset jack (4-pole, CTIA pinout) or a USB-C audio adapter / USB sound
     card with a microphone input. Not every adapter passes 17 kHz unattenuated: if the noise
     in the spectrum drops off well below 20 kHz, try another one.
   - *Windows:* microphone or line input of the sound card, or a USB sound card. The diodes are
     required here too. Choose "Unprocessed" in the app's audio dialog and switch off audio
     enhancements for the input in the Windows sound settings, so that noise suppression,
     AGC or echo cancellation do not distort the signal.
4. **A quiet location.** Switching power supplies, LED lamps, screens and chargers radiate
   strongly at VLF. Keep the antenna (and especially a ferrite rod) at least 1–2 m away from
   the device and its charger; outdoors and on battery power works best.
5. **Realistic expectations.** SAQ transmits only on a few days a year (e.g. Alexanderson Day
   in summer, Christmas Eve); the dates are announced on [alexander.n.se](https://alexander.n.se).
   In between, use the built-in test signal, or check your antenna with the other VLF
   transmitters visible in the spectrum (18–24 kHz). Several hundred kilometres from Grimeton
   a ferrite rod directly on the input is only just enough; a large loop or a long wire gives
   much more signal.

Use at your own risk: the authors are not liable for damage to devices caused by connected
antennas (see the [license](LICENSE)).

**Deutsch, kurz:** SAQ Listener ist ein *Soundkarten-Empfänger*. Das Antennensignal geht
über eine kleine Schutzschaltung in den Audioeingang (Headset-Buchse, Mikrofon-/Line-Eingang,
USB-Soundkarte); ohne Antenne am Eingang empfängt die App nichts, das eingebaute Mikrofon
nimmt keine Funksignale auf. Niemals einen Draht ohne Vorwiderstand und Dioden direkt
anschließen. Schaltungen, Bauteilwerte und Abgleich:
[Antennenanschluss – Schaltungen](https://dl1kvn.github.io/saq-listener/anschluss-antenne.html).

## Features

- Own signal processing at 48 kHz: complex mixer, decimation to 12 kHz, complex band-pass
  filters 300 / 1000 / 2400 Hz (Kaiser window, upper sideband, > 110 dB image rejection),
  interpolation back to 48 kHz
- Spectrum 5–24 kHz and waterfall; tune by swiping, double-tap or step buttons
- "Tune SAQ" finds the SAQ carrier around 17.2 kHz and tunes exactly onto it
- AI CW decoder **DeepCW** (ONNX), follows the pitch automatically
- Background reception as a foreground service with notification (Android)
- Selectable and remembered input and output (microphone, headset jack, USB sound card;
  speaker even with a cable plugged in); on Windows any input, raw mode without Windows effects
- Windows: fixed phone-sized window, same features
- Light and dark design, offline info page on connecting antennas (long wire, tuned loop,
  ferrite rod, earth antenna)
- Built-in test signal "VVV DE SAQ" on 17.2 kHz

## Layout

| Path | Contents |
|---|---|
| `lib/` | Flutter UI (spectrum, waterfall, decoder, splash, theme, EN/DE texts) |
| `android/app/src/main/kotlin/` | Audio engine, DSP (`SaqDsp.kt`), service, decoder binding, info page |
| `android/app/src/main/cpp/` | DeepCW (`cw_deep.cpp`) and JNI bridge |
| `android/app/src/main/assets/` | Decoder ONNX models, antenna pages (EN/DE) – also used by the Windows build |
| `windows/runner/` | Windows: WASAPI audio, DSP port (`saq_dsp.cpp`), channels to Flutter |
| `windows/installer/` | Windows setup (Inno Setup) and its build script |
| `docs/` | Antenna connection sheets (EN/DE), served at [dl1kvn.github.io/saq-listener](https://dl1kvn.github.io/saq-listener/antenna-connection_en.html) |
| `test_signals/` | Test WAVs at 17.2 kHz (carrier and Morse) |

## Build

```
flutter build apk --release --split-per-abi
```

Release signing: put a `key.properties` (storeFile, storePassword, keyAlias, keyPassword) into
`android/`; without it release builds are signed with the debug key.

On the first build CMake downloads the `onnxruntime-android` AAR (1.20.0) for its headers.

Windows (Visual Studio 2022 with C++ desktop, [Inno Setup 6](https://jrsoftware.org/isinfo.php) for the setup):

```
powershell -ExecutionPolicy Bypass -File windows\installer\build_installer.ps1
```

The script builds the release and writes `build\installer\saq-listener-<version>-windows-setup.exe`
plus a copy `saq-listener-windows-setup.exe` for the permanent download link. CMake downloads
`onnxruntime-win-x64` (1.20.0, SHA-256 checked) on the first build. The Windows DSP in
`windows/runner/saq_dsp.cpp` is a 1:1 port of `SaqDsp.kt`: change both together.
DSP tests: `cd android && ./gradlew :app:testDebugUnitTest`

## License

MIT, see [LICENSE](LICENSE). No warranty.

Third-party: DeepCW (MIT, Copyright (c) 2026 e04, github.com/e04/deepcw-engine),
ONNX Runtime (MIT, Microsoft), Flutter (BSD).

The idea of a sound-card receiver for SAQ comes from *SAQrx* by Johan Bodin SM6LKM.
