import 'package:flutter/foundation.dart';

/// UI language: 'en' (default) or 'de'.
final appLang = ValueNotifier<String>('en');

bool get isDe => appLang.value == 'de';

/// Picks the German or English text.
String tr(String de, String en) => isDe ? de : en;

/// kHz with three decimals, decimal comma in German.
String fmtKhz(double hz) {
  final s = (hz / 1000).toStringAsFixed(3);
  return isDe ? s.replaceAll('.', ',') : s;
}
