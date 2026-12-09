import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'l10n.dart';
import 'splash.dart';
import 'theme.dart';

void main() => runApp(const SaqListenerApp());

/// Light or dark, persisted in the native preferences.
final themeMode = ValueNotifier<ThemeMode>(ThemeMode.dark);

const _control = MethodChannel('saqrx/control');

Future<void> loadPrefs() async {
  final v = await _control.invokeMethod<String>('getPref', {'key': 'theme'});
  if (v == 'light') themeMode.value = ThemeMode.light;
  final l = await _control.invokeMethod<String>('getPref', {'key': 'lang'});
  if (l == 'de') appLang.value = 'de';
}

/// Switches between English (default) and German, persisted.
void toggleLang() {
  appLang.value = isDe ? 'en' : 'de';
  _control.invokeMethod<void>('setPref', {'key': 'lang', 'value': appLang.value});
}

void toggleThemeMode() {
  final light = themeMode.value == ThemeMode.dark;
  themeMode.value = light ? ThemeMode.light : ThemeMode.dark;
  _control.invokeMethod<void>('setPref', {'key': 'theme', 'value': light ? 'light' : 'dark'});
}

class SaqListenerApp extends StatefulWidget {
  const SaqListenerApp({super.key});

  @override
  State<SaqListenerApp> createState() => _SaqListenerAppState();
}

class _SaqListenerAppState extends State<SaqListenerApp> {
  @override
  void initState() {
    super.initState();
    loadPrefs();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeMode,
      builder: (context, mode, _) => MaterialApp(
        title: 'SAQ Listener',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: mode,
        home: const SplashPage(),
      ),
    );
  }
}
