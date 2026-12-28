import 'package:flutter/widgets.dart';

import 'side_nav.dart' show accent;

/// O símbolo do VoltzCine: um V com um braço de fita de filme e um raio no
/// corte entre os dois. O mesmo desenho dos ícones do app, numa grade de 108.
abstract final class VoltzShape {
  /// Só o contorno, sem o raio nem os furos.
  static final Path whole = Path()
    ..addPolygon(const [
      Offset(23, 25.4),
      Offset(22.4, 25.6),
      Offset(21.9, 26),
      Offset(21.6, 26.6),
      Offset(21.7, 27.3),
      Offset(42.9, 82.1),
      Offset(43.3, 82.5),
      Offset(43.9, 82.6),
      Offset(64.1, 82.6),
      Offset(64.8, 82.4),
      Offset(65.3, 81.7),
      Offset(86.3, 27.3),
      Offset(86.4, 26.6),
      Offset(86.1, 26),
      Offset(85.6, 25.6),
      Offset(85, 25.4),
    ], true);

  static final Path mark = Path()
    ..fillType = PathFillType.evenOdd
    ..addPolygon(const [
      Offset(22.4, 25.6),
      Offset(21.9, 26),
      Offset(21.7, 26.4),
      Offset(21.6, 26.8),
      Offset(21.7, 27.3),
      Offset(42.7, 81.7),
      Offset(43, 82.2),
      Offset(43.7, 82.6),
      Offset(48.2, 82.6),
      Offset(48.8, 82.5),
      Offset(49.3, 82),
      Offset(49.5, 81.7),
      Offset(57.4, 57.3),
      Offset(57.2, 56.5),
      Offset(56.9, 56.2),
      Offset(56.3, 55.9),
      Offset(48.4, 55.9),
      Offset(59.5, 27.3),
      Offset(59.6, 26.6),
      Offset(59.4, 26.2),
      Offset(59.2, 25.8),
      Offset(58.8, 25.6),
      Offset(58.2, 25.4),
      Offset(23, 25.4),
    ], true)
    ..addPolygon(const [
      Offset(42, 36.9),
      Offset(41.8, 37.8),
      Offset(41.1, 38.3),
      Offset(35, 40.7),
      Offset(34.5, 40.8),
      Offset(33.9, 40.6),
      Offset(33.4, 40.3),
      Offset(33.2, 39.9),
      Offset(30.8, 33.7),
      Offset(30.7, 33.3),
      Offset(30.8, 32.7),
      Offset(31.2, 32.2),
      Offset(31.6, 31.9),
      Offset(37.8, 29.6),
      Offset(38.4, 29.5),
      Offset(38.8, 29.6),
      Offset(39.3, 30),
      Offset(39.5, 30.4),
    ], true)
    ..addPolygon(const [
      Offset(46.4, 52.7),
      Offset(46.3, 53.6),
      Offset(45.8, 54.2),
      Offset(39.4, 56.7),
      Offset(39, 56.8),
      Offset(38.4, 56.7),
      Offset(37.9, 56.3),
      Offset(37.6, 55.9),
      Offset(35.3, 49.7),
      Offset(35.2, 49.1),
      Offset(35.3, 48.7),
      Offset(35.7, 48.2),
      Offset(36.1, 48),
      Offset(42.2, 45.6),
      Offset(42.9, 45.5),
      Offset(43.3, 45.6),
      Offset(43.8, 46),
      Offset(44, 46.4),
    ], true)
    ..addPolygon(const [
      Offset(50.8, 68.6),
      Offset(50.9, 69.4),
      Offset(50.6, 70),
      Offset(50.2, 70.2),
      Offset(43.9, 72.7),
      Offset(43, 72.7),
      Offset(42.5, 72.4),
      Offset(42.1, 71.9),
      Offset(39.7, 65.8),
      Offset(39.7, 64.9),
      Offset(40, 64.3),
      Offset(40.5, 64),
      Offset(46.7, 61.6),
      Offset(47.5, 61.6),
      Offset(48.1, 61.9),
      Offset(48.5, 62.4),
    ], true)
    ..addPolygon(const [
      Offset(64.7, 82.5),
      Offset(65, 82.2),
      Offset(65.3, 81.7),
      Offset(86.3, 27.3),
      Offset(86.4, 26.8),
      Offset(86.2, 26.2),
      Offset(85.8, 25.7),
      Offset(85.4, 25.5),
      Offset(65.3, 25.4),
      Offset(64.8, 25.5),
      Offset(64.3, 25.8),
      Offset(64, 26.3),
      Offset(54.8, 50.2),
      Offset(54.7, 50.9),
      Offset(54.9, 51.5),
      Offset(55.4, 51.9),
      Offset(55.8, 52.1),
      Offset(63.3, 52.1),
      Offset(53.8, 80.8),
      Offset(53.8, 81.6),
      Offset(54.3, 82.3),
      Offset(55.1, 82.6),
      Offset(64.1, 82.6),
    ], true);

  /// Para tamanhos pequenos: dois furos maiores e o corte mais largo.
  static final Path small = Path()
    ..fillType = PathFillType.evenOdd
    ..addPolygon(const [
      Offset(22.3, 25.5),
      Offset(21.8, 25.7),
      Offset(21.6, 26),
      Offset(21.5, 26.4),
      Offset(21.6, 26.9),
      Offset(42.7, 81.9),
      Offset(43.1, 82.4),
      Offset(43.6, 82.6),
      Offset(47.8, 82.6),
      Offset(48.3, 82.5),
      Offset(48.7, 82.1),
      Offset(48.9, 81.8),
      Offset(56.8, 57.6),
      Offset(56.6, 57.1),
      Offset(56.4, 56.8),
      Offset(55.8, 56.5),
      Offset(47.6, 56.5),
      Offset(59, 26.9),
      Offset(59.1, 26.5),
      Offset(59, 26),
      Offset(58.7, 25.6),
      Offset(58, 25.4),
    ], true)
    ..addPolygon(const [
      Offset(41.5, 39.7),
      Offset(41.4, 40.4),
      Offset(41.1, 40.8),
      Offset(40.8, 40.9),
      Offset(35.1, 43.1),
      Offset(34.8, 43.2),
      Offset(34.3, 43.1),
      Offset(34, 42.9),
      Offset(33.7, 42.5),
      Offset(30.9, 35.3),
      Offset(30.9, 35),
      Offset(31, 34.5),
      Offset(31.3, 34.1),
      Offset(31.6, 33.9),
      Offset(37.2, 31.7),
      Offset(37.7, 31.6),
      Offset(38.1, 31.7),
      Offset(38.5, 32),
      Offset(38.6, 32.3),
    ], true)
    ..addPolygon(const [
      Offset(46, 56.1),
      Offset(46.1, 56.8),
      Offset(45.8, 57.2),
      Offset(45.6, 57.5),
      Offset(39.8, 59.7),
      Offset(39.2, 59.8),
      Offset(38.9, 59.7),
      Offset(38.6, 59.5),
      Offset(38.3, 59.1),
      Offset(35.6, 51.9),
      Offset(35.5, 51.6),
      Offset(35.6, 51),
      Offset(35.9, 50.6),
      Offset(36.2, 50.5),
      Offset(41.8, 48.3),
      Offset(42.2, 48.2),
      Offset(42.7, 48.3),
      Offset(43.1, 48.6),
      Offset(43.3, 48.9),
    ], true)
    ..addPolygon(const [
      Offset(64.6, 82.6),
      Offset(65, 82.3),
      Offset(65.3, 81.9),
      Offset(86.4, 26.9),
      Offset(86.5, 26.4),
      Offset(86.4, 26),
      Offset(86.2, 25.7),
      Offset(85.7, 25.5),
      Offset(65.7, 25.4),
      Offset(65.2, 25.5),
      Offset(64.9, 25.7),
      Offset(64.6, 26.1),
      Offset(55.4, 50),
      Offset(55.4, 50.6),
      Offset(55.5, 51),
      Offset(55.8, 51.3),
      Offset(56.3, 51.5),
      Offset(64, 51.5),
      Offset(54.3, 81.2),
      Offset(54.3, 81.8),
      Offset(54.7, 82.4),
      Offset(55.3, 82.6),
    ], true);
}

class VoltzMark extends StatelessWidget {
  const VoltzMark({super.key, required this.size, this.color = accent});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'VoltzCine',
      child: CustomPaint(size: Size.square(size), painter: _MarkPainter(color)),
    );
  }
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Sem a margem que os ícones do app precisam em volta.
    const area = Rect.fromLTWH(20, 20, 68, 68);
    canvas.scale(size.width / area.width);
    canvas.translate(-area.left, -area.top);
    canvas.drawPath(size.width <= 40 ? VoltzShape.small : VoltzShape.mark, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color;
}
