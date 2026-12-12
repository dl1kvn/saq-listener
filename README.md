# SAQ Listener

Sound-card VLF receiver for Android, Windows, Linux and the browser (5–24 kHz), made for the very-low-frequency station
**SAQ Grimeton (17.2 kHz)**. Made with Flutter by DL1KVN & Claude.

**Try it in the browser, no installation: [qlogger.de/saq](https://qlogger.de/saq/)**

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

**[⬇ Download SAQ Listener for Linux (tar.gz)](https://github.com/dl1kvn/saq-listener/releases/latest/download/saq-listener-linux-x64.tar.gz)**
– 64-bit x86 with GTK 3 and PulseAudio or PipeWire (glibc 2.34 or newer: Ubuntu 22.04, Debian 12,
Fedora 35 or newer). No root rights needed:

```
tar xzf saq-listener-linux-x64.tar.gz
cd saq-listener-*-linux-x64
./saq_listener        # start directly
./install.sh          # optional: adds SAQ Listener to the application menu (./uninstall.sh removes it)
```

Choose the input in the app's audio dialog (any PulseAudio/PipeWire source, e.g. the line or
microphone input of the sound card or a USB sound card). Turn off any noise suppression or echo
cancellation module for that source, and check in `pavucontrol` that the input level is not at 0.

**[🌐 Open SAQ Listener in the browser](https://qlogger.de/saq/)**
– Chrome, Edge or another Chromium browser on a PC (Firefox may refuse 48 kHz input on some
sound cards). Allow microphone access, then choose the sound-card input your antenna is connected to.
The browser version switches off echo cancellation, noise suppression and automatic gain,
and runs the same signal processing as the apps (spectrum, waterfall, filters, test signal)
and the CW decoder DeepCW. The decoder (about 26 MB) is downloaded only when you switch it on.

All versions, smaller per-device APKs and release notes: [Releases](https://github.com/dl1kvn/saq-listener/releases)

<p>
  <img src="screens/dark.png" width="360" alt="Dark design">
  <img src="screens/light.png" width="360" alt="Light design">
</p>

English, German and Swedish UI (switch EN/DE/SV in the app, English is the default).
Deutsche Oberfläche: in der App oben auf „DE“ tippen. Svenskt gränssnitt: tryck på ”SV” upptill i appen.

## Requirements (sound-card receiver)

SAQ transmits on 17.2 kHz, i.e. inside the audio range. Any audio input that samples at
48 kHz can in principle "hear" it, provided an antenna is connected and the input passes
signals up to about 20 kHz. What you need:

1. **An antenna on the audio input.** Long wire (5–30 m), tuned loop, ferrite rod or earth
   antenna. Schematics, part values, tuning and plug pinout:
   **[Antenna connection – circuits (English)](https://dl1kvn.github.io/saq-listener/antenna-connection_en.html)**
   · **[Antennenanschluss – Schaltungen (Deutsch)](https://dl1kvn.github.io/saq-listener/anschluss-antenne.html)**
   · **[Antennanslutning – kretsar (svenska)](https://dl1kvn.github.io/saq-listener/antennanslutning_sv.html)**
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
- Windows and Linux: fixed phone-sized window, same features (Linux: any PulseAudio/PipeWire input)
- Browser version at [qlogger.de/saq](https://qlogger.de/saq/): same receiver (DSP in an AudioWorklet) and DeepCW decoder (ONNX Runtime Web in a Web Worker)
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
| `linux/runner/` | Linux: PulseAudio audio, channels to Flutter (DSP and decoder shared with `windows/runner/`) |
| `linux/packaging/` | Linux tarball build script, menu entry install/uninstall |
| `web/` | Browser version: page, `saq_audio.js` (audio input, settings), `saq_worklet.js` (DSP port in an AudioWorklet), `cw_worker.js` (DeepCW port in a Web Worker) |
| `web_build/` | Browser build and FTP upload scripts |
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

Linux (on Linux or in WSL; `sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libpulse-dev`):

```
linux/packaging/build_release.sh
```

writes `build/linux-release/saq-listener-<version>-linux-x64.tar.gz` plus a copy
`saq-listener-linux-x64.tar.gz` for the permanent download link. CMake downloads
`onnxruntime-linux-x64` (1.20.0, SHA-256 checked) on the first build. The Linux runner compiles
`windows/runner/saq_dsp.cpp` and `cw_decoder.cpp` directly, so there is no third DSP copy.
Build on the oldest distribution you want to support: the binary needs the glibc of the build system (Ubuntu 22.04: 2.34+).

Browser (served from a sub-folder, default `/saq/`):

```
powershell -ExecutionPolicy Bypass -File web_build\build_web.ps1 -BaseHref /saq/
```

writes `build\web` (copy its contents, including `.htaccess`, to the web server). The DSP runs in
`web/saq_worklet.js`, a JavaScript port of `saq_dsp.cpp`: change it together with the other two.
The decoder runs in `web/cw_worker.js`, a JavaScript port of `cw_deep.cpp` (change both together);
the script copies `model.onnx` and downloads `onnxruntime-web` (1.20.0, SHA-256 checked) from npm.
The page needs HTTPS (or localhost) for microphone access.

## License

MIT, see [LICENSE](LICENSE). No warranty.

Third-party: DeepCW (MIT, Copyright (c) 2026 e04, github.com/e04/deepcw-engine),
ONNX Runtime (MIT, Microsoft), Flutter (BSD).

The idea of a sound-card receiver for SAQ comes from *SAQrx* by Johan Bodin SM6LKM.
