import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Os ícones do menu no visual Nothing, desenhados em pontos numa grade 11×11.
enum DotIcon {
  home([
    '.....#.....',
    '....###....',
    '...##.##...',
    '..##...##..',
    '.##.....##.',
    '##.......##',
    '.#..###..#.',
    '.#..#.#..#.',
    '.#..#.#..#.',
    '.#..#.#..#.',
    '.####.####.',
  ]),
  addons([
    '#####.#####',
    '#...#.#...#',
    '#...#.#...#',
    '#...#.#...#',
    '#####.#####',
    '...........',
    '#####...#..',
    '#...#...#..',
    '#...#.#####',
    '#...#...#..',
    '#####...#..',
  ]),
  trackers([
    '...#####...',
    '..#.....#..',
    '.#..###..#.',
    '#..#...#..#',
    '#.#.....#.#',
    '#.#..#..#.#',
    '#.#.....#.#',
    '#..#...#..#',
    '.#..###..#.',
    '..#.....#..',
    '...#####...',
  ]),
  dashboard([
    '.........##',
    '.........##',
    '.........##',
    '......##.##',
    '......##.##',
    '......##.##',
    '...##.##.##',
    '...##.##.##',
    '##.##.##.##',
    '##.##.##.##',
    '##.##.##.##',
  ]),
  settings([
    '....###....',
    '.##.###.##.',
    '.#########.',
    '..##...##..',
    '###.....###',
    '###.....###',
    '###.....###',
    '..##...##..',
    '.#########.',
    '.##.###.##.',
    '....###....',
  ]);

  const DotIcon(this.rows);

  final List<String> rows;
}

class DotIconPainter extends CustomPainter {
  const DotIconPainter(this.icon, {required this.color, this.pulse = 0});

  final DotIcon icon;
  final Color color;

  /// 0 a 1: uma onda que sai do centro e engorda os pontos por onde passa.
  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final rows = icon.rows;
    final cell = size.shortestSide / rows.length;
    final middle = (rows.length - 1) / 2;
    final paint = Paint()..color = color;
    for (var y = 0; y < rows.length; y++) {
      for (var x = 0; x < rows[y].length; x++) {
        if (rows[y][x] != '#') continue;
        final away = math.sqrt(math.pow(x - middle, 2) + math.pow(y - middle, 2)) / middle;
        final here = (pulse * 2.4 - away).clamp(0.0, 1.0);
        final grow = 1 + 0.45 * math.sin(math.pi * here);
        canvas.drawCircle(Offset(x + 0.5, y + 0.5) * cell, cell * 0.4 * grow, paint);
      }
    }
  }

  @override
  bool shouldRepaint(DotIconPainter old) => old.icon != icon || old.color != color || old.pulse != pulse;
}
