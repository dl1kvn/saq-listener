# SAQ Listener

VLF receiver for Android and Windows (5–24 kHz), made for the very-low-frequency station
**SAQ Grimeton (17.2 kHz)**. Made with Flutter by DL1KVN & Claude.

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
| `docs/` | Antenna connection sheets (EN/DE) |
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
