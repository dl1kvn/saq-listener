import 'package:flutter/foundation.dart';

import 'l10n_sv.dart';

/// UI languages, in the order of the switch at the top.
const appLangs = ['en', 'de', 'sv'];

/// UI language: 'en' (default), 'de' or 'sv'.
final appLang = ValueNotifier<String>('en');

bool get isDe => appLang.value == 'de';
bool get isSv => appLang.value == 'sv';

/// Picks the German, English or Swedish text. The Swedish text comes from
/// [sv] or, if not given, from the table in l10n_sv.dart (keyed by the English
/// text); a missing translation falls back to English.
String tr(String de, String en, [String? sv]) {
  if (isDe) return de;
  if (isSv) return sv ?? svTexts[en] ?? en;
  return en;
}

/// kHz with three decimals, decimal comma in German and Swedish.
String fmtKhz(double hz) {
  final s = (hz / 1000).toStringAsFixed(3);
  return isDe || isSv ? s.replaceAll('.', ',') : s;
}
