import 'package:flutter/material.dart';

/// Colours of SAQ Listener, one set per brightness. Read with `Palette.of(context)`.
@immutable
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.bg,
    required this.surface,
    required this.surfaceHi,
    required this.outline,
    required this.mint,
    required this.violet,
    required this.coral,
    required this.amber,
    required this.text,
    required this.textDim,
    required this.textFaint,
    required this.grid,
    required this.waterfallBg,
    required this.cwText,
  });

  final Color bg, surface, surfaceHi, outline;
  final Color mint, violet, coral, amber;
  final Color text, textDim, textFaint;
  final Color grid, waterfallBg, cwText;

  static const dark = Palette(
    bg: Color(0xFF0B1020),
    surface: Color(0xFF141B2E),
    surfaceHi: Color(0xFF1C2540),
    outline: Color(0xFF26304D),
    mint: Color(0xFF3DDBC4),
    violet: Color(0xFF8C7CFF),
    coral: Color(0xFFFF6B7A),
    amber: Color(0xFFFFC857),
    text: Color(0xFFE8ECF8),
    textDim: Color(0xFF8A93B0),
    textFaint: Color(0xFF4A5372),
    grid: Color(0x14FFFFFF),
    waterfallBg: Color(0xFF070A14),
    cwText: Color(0xFF3DDBC4),
  );

  static const light = Palette(
    bg: Color(0xFFF3F5FB),
    surface: Color(0xFFFFFFFF),
    surfaceHi: Color(0xFFE9EDF7),
    outline: Color(0xFFDDE2EF),
    mint: Color(0xFF0E9F8C),
    violet: Color(0xFF6A58F0),
    coral: Color(0xFFE5485C),
    amber: Color(0xFFC98A00),
    text: Color(0xFF151A2D),
    textDim: Color(0xFF5B647F),
    textFaint: Color(0xFF9AA2BA),
    grid: Color(0x14000000),
    waterfallBg: Color(0xFF070A14),
    cwText: Color(0xFF0B7F70),
  );

  static Palette of(BuildContext context) => Theme.of(context).extension<Palette>()!;

  LinearGradient get accent => LinearGradient(colors: [mint, violet]);

  @override
  Palette copyWith() => this;

  @override
  Palette lerp(Palette? other, double t) => t < 0.5 || other == null ? this : other;
}

ThemeData buildTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? Palette.dark : Palette.light;
  final scheme = ColorScheme.fromSeed(seedColor: c.mint, brightness: brightness).copyWith(
    primary: c.mint,
    onPrimary: brightness == Brightness.dark ? const Color(0xFF00201B) : Colors.white,
    secondary: c.violet,
    surface: c.surface,
    onSurface: c.text,
    surfaceContainerHigh: c.surfaceHi,
    outline: c.outline,
    outlineVariant: c.outline,
    error: c.coral,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    extensions: [c],
    scaffoldBackgroundColor: c.bg,
    canvasColor: c.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: c.bg,
      foregroundColor: c.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: 16,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surfaceHi,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.text,
      contentTextStyle: TextStyle(color: c.bg),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: WidgetStatePropertyAll(BorderSide(color: c.outline)),
        backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? c.mint.withValues(alpha: 0.16) : null),
        foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? c.mint : c.textDim),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : c.textDim),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.mint : c.surfaceHi),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
  );
}

/// Rounded card used for all panels.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding, this.margin, this.glow = false});
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;

  /// Accent border, e.g. while the decoder runs.
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final c = Palette.of(context);
    return Container(
      margin: margin ?? const EdgeInsets.fromLTRB(12, 4, 12, 4),
      padding: padding,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: glow ? c.mint.withValues(alpha: 0.5) : c.outline),
      ),
      child: child,
    );
  }
}
