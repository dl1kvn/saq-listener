import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'home_page.dart';
import 'l10n.dart';

/// Animated intro: the six Grimeton masts rise, the antenna wires are strung,
/// "SAQ" lights up and radio waves spread out. Then it fades into the receiver.
/// Geometry matches the launcher icon (1024-unit design box).
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  )..forward().whenComplete(_finish);

  bool _done = false;

  void _finish() {
    if (_done || !mounted) return;
    _done = true;
    Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 500),
      pageBuilder: (_, _, _) => const HomePage(),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    if (reduceMotion && _c.value < 1) _c.value = 1;
    return GestureDetector(
      onTap: _finish, // tap to skip
      child: Scaffold(
        body: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(
            size: Size.infinite,
            painter: _SplashPainter(_c.value),
          ),
        ),
      ),
    );
  }
}

class _SplashPainter extends CustomPainter {
  _SplashPainter(this.t);

  /// Animation progress 0..1.
  final double t;

  static const _bgTop = Color(0xFF0B1020);
  static const _bgBottom = Color(0xFF241B55);
  static const _tower = Color(0xFFE6F0EE);
  static const _wire = Color(0xFFFF7864);
  static const _green = Color(0xFF3DDBC4);

  /// Maps t into a 0..1 sub-interval, eased.
  double _seg(double a, double b, [Curve curve = Curves.easeOutCubic]) =>
      curve.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_bgTop, _bgBottom],
        ).createShader(rect),
    );
    // horizon glow
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(size.width / 2, size.height * 0.95),
          width: size.width * 1.6,
          height: size.height * 0.6),
      Paint()
        ..color = const Color(0xFF8C7CFF).withValues(alpha: 0.30 * _seg(0, 0.4))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 80),
    );

    // design box: 1024 units, scene occupies roughly x 280..740, y 250..740
    final unit = math.min(size.width, size.height * 0.8) / 640;
    canvas.save();
    canvas.translate(size.width / 2 - 512 * unit, size.height * 0.46 - 495 * unit);
    canvas.scale(unit);

    const n = 6, x0 = 318.0, x1 = 706.0, top = 478.0, base = 736.0, arm = 22.0;
    final xs = [for (var i = 0; i < n; i++) x0 + i * (x1 - x0) / (n - 1)];
    final towerPaint = Paint()..color = _tower;

    // ground line
    final g = _seg(0, 0.15);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTRB(512 - 226 * g, base - 1, 512 + 226 * g, base + 9), const Radius.circular(5)),
      towerPaint,
    );

    // radio waves from the antenna (behind the masts)
    final wavesT = _seg(0.55, 1.0, Curves.linear);
    if (wavesT > 0) {
      for (var k = 0; k < 3; k++) {
        final p = (wavesT * 1.6 - k * 0.3);
        if (p <= 0 || p >= 1) continue;
        final r = 60 + p * 420;
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(512, top), radius: r),
          math.pi * 1.08,
          math.pi * 0.84,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5
            ..color = _green.withValues(alpha: (1 - p) * 0.45),
        );
      }
    }

    // masts rise one after another, crossarm snaps on at the end
    for (var i = 0; i < n; i++) {
      final s = _seg(0.10 + i * 0.06, 0.38 + i * 0.06, Curves.easeOutBack);
      if (s <= 0) continue;
      final x = xs[i];
      final h = (base - top) * s;
      final yTop = base - h;
      final wt = 3.0 + 8.0 * (1 - s.clamp(0.0, 1.0));
      canvas.drawPath(
        Path()
          ..moveTo(x - wt, yTop)
          ..lineTo(x + wt, yTop)
          ..lineTo(x + 11, base)
          ..lineTo(x - 11, base)
          ..close(),
        towerPaint,
      );
      final a = _seg(0.36 + i * 0.06, 0.44 + i * 0.06);
      if (a > 0) {
        canvas.drawRect(Rect.fromLTRB(x - arm * a, yTop - 4, x + arm * a, yTop + 4), towerPaint);
      }
    }

    // antenna wires strung from left to right
    final w = _seg(0.62, 0.80, Curves.easeInOut);
    if (w > 0) {
      final wirePaint = Paint()
        ..color = _wire
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round;
      final end = xs.first + (xs.last - xs.first) * w;
      for (final off in [0.0]) {
        final path = Path();
        var started = false;
        for (var i = 0; i < n - 1; i++) {
          final a = xs[i], b = xs[i + 1];
          for (var j = 0; j <= 20; j++) {
            final tt = j / 20;
            final x = a + (b - a) * tt;
            if (x > end) break;
            final p = Offset(x + off, top - 4 + 16 * 4 * tt * (1 - tt));
            started ? path.lineTo(p.dx, p.dy) : path.moveTo(p.dx, p.dy);
            started = true;
          }
        }
        canvas.drawPath(path, wirePaint);
      }
    }

    // "SAQ" lights up
    final txt = _seg(0.70, 0.90);
    if (txt > 0) {
      final tp = TextPainter(
        text: TextSpan(
          text: 'SAQ',
          style: TextStyle(
            color: _green.withValues(alpha: txt),
            fontSize: 150,
            fontWeight: FontWeight.w900,
            letterSpacing: 6,
            shadows: [Shadow(color: _green.withValues(alpha: 0.5 * txt), blurRadius: 30)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.save();
      final sc = 0.85 + 0.15 * txt;
      canvas.translate(512, 340);
      canvas.scale(sc);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }

    // 17.2 kHz waveform drawn beneath the letters
    final wave = _seg(0.78, 0.95, Curves.easeInOut);
    if (wave > 0) {
      final path = Path();
      for (var x = 0.0; x <= 226 * wave; x += 2) {
        final p = Offset(400 + x, 440 + 12 * math.sin(x / 18));
        x == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = _green
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.restore();

    // caption
    final cap = _seg(0.82, 1.0);
    if (cap > 0) {
      final tp = TextPainter(
        textAlign: TextAlign.center,
        text: TextSpan(children: [
          TextSpan(
            text: 'SAQ Listener\n',
            style: TextStyle(
                color: Colors.white.withValues(alpha: cap), fontSize: 22, fontWeight: FontWeight.w700),
          ),
          TextSpan(
            text: tr('VLF-Empfänger · Grimeton 17,2 kHz\n\n', 'VLF receiver · Grimeton 17.2 kHz\n\n'),
            style: TextStyle(color: const Color(0xFFB4ACFF).withValues(alpha: cap), fontSize: 15),
          ),
          TextSpan(
            text: 'made with Flutter by DL1KVN & Claude',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.6 * cap), fontSize: 13),
          ),
        ]),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width);
      tp.paint(canvas, Offset((size.width - tp.width) / 2, size.height * 0.77 + 12 * (1 - cap)));
    }
  }

  @override
  bool shouldRepaint(covariant _SplashPainter old) => old.t != t;
}
