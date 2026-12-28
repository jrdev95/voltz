import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Círculo de borda ondulada do Material Expressive.
Path cookiePath(Size size, {int waves = 9}) {
  final c = size.center(Offset.zero);
  Offset at(int i) {
    final a = math.pi * i / waves;
    final r = i.isEven ? 0.53 : 0.44;
    return c + Offset(math.sin(a) * r * size.width, -math.cos(a) * r * size.height);
  }

  final path = Path();
  final start = Offset.lerp(at(2 * waves - 1), at(0), 0.5)!;
  path.moveTo(start.dx, start.dy);
  for (var i = 0; i < 2 * waves; i++) {
    final p = at(i);
    final end = Offset.lerp(p, at(i + 1), 0.5)!;
    path.quadraticBezierTo(p.dx, p.dy, end.dx, end.dy);
  }
  return path..close();
}

class CookieClipper extends CustomClipper<Path> {
  const CookieClipper();

  @override
  Path getClip(Size size) => cookiePath(size);

  @override
  bool shouldReclip(CookieClipper old) => false;
}

class CookiePainter extends CustomPainter {
  const CookiePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(cookiePath(size), Paint()..color = color);

  @override
  bool shouldRepaint(CookiePainter old) => old.color != color;
}

/// Barra de progresso em onda, com o resto em linha reta.
class WavePainter extends CustomPainter {
  const WavePainter({
    required this.value,
    required this.color,
    required this.track,
    this.buffer = 0,
    this.loaded,
    this.stroke = 4,
    this.amplitude = 3,
    this.length = 18,
    this.thumb = 0,
  });

  final double value;
  final Color color;
  final Color track;

  /// O que já foi baixado, em [loaded].
  final double buffer;
  final Color? loaded;
  final double stroke;
  final double amplitude;
  final double length;

  /// Altura do marcador (0 = sem ele).
  final double thumb;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    final y = size.height / 2;
    final left = stroke / 2;
    final right = size.width - stroke / 2;
    final x = left + (right - left) * value.clamp(0.0, 1.0);
    final gap = thumb > 0 ? stroke * 2.2 : stroke * 1.8;
    void line(double from, double to, Color c) {
      if (to > from) canvas.drawLine(Offset(from, y), Offset(to, y), pen..color = c);
    }

    line(x + gap, right, track);
    if (loaded != null) line(x + gap, left + (right - left) * buffer.clamp(0.0, 1.0), loaded!);
    final end = thumb > 0 ? x - gap : x;
    if (end > left) {
      final wave = Path()..moveTo(left, y);
      for (var px = left + 2; px < end; px += 2) {
        // Começa e termina no meio: a onda nasce e some sem degrau.
        final edge = math.min(1.0, math.min(px - left, end - px) / (length / 2));
        wave.lineTo(px, y - math.sin((px - left) / length * 2 * math.pi) * amplitude * edge);
      }
      wave.lineTo(end, y);
      canvas.drawPath(
        wave,
        pen
          ..color = color
          ..strokeJoin = StrokeJoin.round,
      );
    }
    if (thumb > 0) canvas.drawLine(Offset(x, y - thumb / 2), Offset(x, y + thumb / 2), pen..color = color);
  }

  @override
  bool shouldRepaint(WavePainter old) =>
      old.value != value ||
      old.buffer != buffer ||
      old.color != color ||
      old.track != track ||
      old.thumb != thumb;
}

/// Progresso em fileiras de pontos, com o ponto atual em [now].
class DotBarPainter extends CustomPainter {
  const DotBarPainter({
    required this.value,
    required this.now,
    this.buffer = 0,
    this.rows = 3,
    this.radius = 3.4,
    this.step = 10,
  });

  final double value;
  final double buffer;
  final Color now;
  final int rows;
  final double radius;
  final double step;

  @override
  void paint(Canvas canvas, Size size) {
    final columns = math.max(2, ((size.width - radius * 2) / step).floor() + 1);
    final gap = (size.width - radius * 2) / (columns - 1);
    final current = (value.clamp(0.0, 1.0) * (columns - 1)).round();
    final ready = (buffer.clamp(0.0, 1.0) * (columns - 1)).round();
    final top = size.height / 2 - (rows - 1) * step / 2;
    final paint = Paint();
    for (var i = 0; i < columns; i++) {
      paint.color = i == current
          ? now
          : i < current
          ? Colors.white
          : i <= ready
          ? const Color(0xFFA0A0A0)
          : const Color(0xFF5E5E5E);
      for (var r = 0; r < rows; r++) {
        canvas.drawCircle(Offset(radius + i * gap, top + r * step), radius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(DotBarPainter old) => old.value != value || old.buffer != buffer || old.now != now;
}

/// Força de uma fonte: duas fileiras de pontos.
class StrengthPainter extends CustomPainter {
  const StrengthPainter(this.on, this.color);

  final int on;
  final Color color;

  static const total = 18;
  static const size = Size(78, 16);

  @override
  void paint(Canvas canvas, Size _) {
    for (var i = 0; i < total; i++) {
      canvas.drawCircle(
        Offset(3 + (i % 9) * 9, 3 + (i ~/ 9) * 9),
        3,
        Paint()..color = i < on ? color : color.withValues(alpha: 0.22),
      );
    }
  }

  @override
  bool shouldRepaint(StrengthPainter old) => old.on != on || old.color != color;
}

/// A luz na borda do vidro: forte em cima, quase nada embaixo.
class GlassEdgePainter extends CustomPainter {
  const GlassEdgePainter(this.radius);

  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(math.min(radius, size.shortestSide / 2))),
      Paint()
        ..style = PaintingStyle.stroke
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x73FFFFFF), Color(0x24FFFFFF), Color(0x1AFFFFFF)],
          stops: [0, 0.35, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(GlassEdgePainter old) => old.radius != radius;
}
