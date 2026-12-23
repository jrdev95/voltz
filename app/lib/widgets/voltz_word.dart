import 'package:flutter/widgets.dart';

import 'side_nav.dart' show accent;

/// O nome "VoltzCine" em desenho, letra por letra: assim o app não precisa
/// carregar uma fonte inteira só para ele. Letras da Unbounded ExtraBold
/// (licença livre SIL OFL), numa grade em que as maiúsculas têm 100 de altura.
abstract final class VoltzWord {
  static const top = -11.6;
  static const width = 822.1;
  static const height = 113.9;

  /// Branco em "Voltz", amarelo do símbolo em "Cine".
  static Color colorOf(int letter) => letter < 5 ? const Color(0xFFFFFFFF) : accent;

  static final letters = <Path>[
    Path()
      ..moveTo(70.3, 85.9)
      ..lineTo(57.3, 85.9)
      ..lineTo(94.4, 0)
      ..lineTo(126.9, 0)
      ..lineTo(81.1, 100)
      ..lineTo(45.7, 100)
      ..lineTo(-0.1, 0)
      ..lineTo(33.1, 0)
      ..close(),
    Path()
      ..moveTo(166.7, 102.3)
      ..quadraticBezierTo(151.9, 102.3, 140.7, 97.2)
      ..quadraticBezierTo(129.5, 92.1, 123.2, 83)
      ..quadraticBezierTo(117, 73.9, 117, 61.9)
      ..quadraticBezierTo(117, 49.6, 123.2, 40.5)
      ..quadraticBezierTo(129.5, 31.3, 140.7, 26.3)
      ..quadraticBezierTo(151.9, 21.3, 166.8, 21.3)
      ..quadraticBezierTo(181.6, 21.3, 192.8, 26.3)
      ..quadraticBezierTo(204, 31.3, 210.2, 40.5)
      ..quadraticBezierTo(216.4, 49.6, 216.4, 61.9)
      ..quadraticBezierTo(216.4, 73.9, 210.2, 83)
      ..quadraticBezierTo(204, 92.1, 192.8, 97.2)
      ..quadraticBezierTo(181.6, 102.3, 166.7, 102.3)
      ..close()
      ..moveTo(166.8, 79.9)
      ..quadraticBezierTo(172.8, 79.9, 177, 77.7)
      ..quadraticBezierTo(181.2, 75.6, 183.4, 71.5)
      ..quadraticBezierTo(185.6, 67.5, 185.6, 61.9)
      ..quadraticBezierTo(185.6, 56.1, 183.4, 52.1)
      ..quadraticBezierTo(181.2, 48, 177, 45.9)
      ..quadraticBezierTo(172.8, 43.7, 166.8, 43.7)
      ..quadraticBezierTo(160.8, 43.7, 156.6, 45.9)
      ..quadraticBezierTo(152.3, 48, 150.1, 52.1)
      ..quadraticBezierTo(147.9, 56.1, 147.9, 61.7)
      ..quadraticBezierTo(147.9, 67.5, 150.1, 71.5)
      ..quadraticBezierTo(152.3, 75.6, 156.6, 77.7)
      ..quadraticBezierTo(160.8, 79.9, 166.8, 79.9)
      ..close(),
    Path()
      ..moveTo(228.6, -2.7)
      ..lineTo(259.1, -2.7)
      ..lineTo(259.1, 100)
      ..lineTo(228.6, 100)
      ..close(),
    Path()
      ..moveTo(268.5, 46)
      ..lineTo(268.5, 32.8)
      ..lineTo(283.7, 25.9)
      ..lineTo(297, 2.9)
      ..lineTo(314.4, 2.9)
      ..lineTo(314.4, 23.6)
      ..lineTo(345.3, 23.6)
      ..lineTo(345.3, 46)
      ..lineTo(314.4, 46)
      ..lineTo(314.4, 65.1)
      ..quadraticBezierTo(314.4, 72.8, 317.4, 76)
      ..quadraticBezierTo(320.4, 79.2, 329.2, 79.2)
      ..quadraticBezierTo(334.6, 79.2, 338.9, 78.3)
      ..quadraticBezierTo(343.2, 77.5, 346.6, 76.1)
      ..lineTo(346.6, 98.7)
      ..quadraticBezierTo(342.4, 100, 335.8, 101.1)
      ..quadraticBezierTo(329.3, 102.3, 322.1, 102.3)
      ..quadraticBezierTo(309, 102.3, 300.6, 98.3)
      ..quadraticBezierTo(292.1, 94.3, 287.9, 86.8)
      ..quadraticBezierTo(283.7, 79.3, 283.7, 69.2)
      ..lineTo(283.7, 46)
      ..close(),
    Path()
      ..moveTo(356.9, 100)
      ..lineTo(356.9, 78.9)
      ..lineTo(407.3, 41.9)
      ..lineTo(429.2, 45.2)
      ..lineTo(357.2, 45.2)
      ..lineTo(357.2, 23.6)
      ..lineTo(440.8, 23.6)
      ..lineTo(440.8, 44.7)
      ..lineTo(390.4, 81.7)
      ..lineTo(371.9, 78.4)
      ..lineTo(441.1, 78.4)
      ..lineTo(441.1, 100)
      ..close(),
    Path()
      ..moveTo(567.4, 57.5)
      ..quadraticBezierTo(565.8, 70.8, 558.1, 80.9)
      ..quadraticBezierTo(550.4, 91.1, 537.8, 96.7)
      ..quadraticBezierTo(525.2, 102.3, 509, 102.3)
      ..quadraticBezierTo(491.4, 102.3, 478.2, 95.7)
      ..quadraticBezierTo(465, 89.2, 457.6, 77.5)
      ..quadraticBezierTo(450.3, 65.7, 450.3, 50)
      ..quadraticBezierTo(450.3, 34.3, 457.6, 22.5)
      ..quadraticBezierTo(465, 10.8, 478.2, 4.3)
      ..quadraticBezierTo(491.4, -2.3, 509, -2.3)
      ..quadraticBezierTo(525.2, -2.3, 537.8, 3.3)
      ..quadraticBezierTo(550.4, 8.9, 558.1, 19)
      ..quadraticBezierTo(565.8, 29.1, 567.4, 42.5)
      ..lineTo(536.2, 42.5)
      ..quadraticBezierTo(534.8, 36.8, 531.3, 32.7)
      ..quadraticBezierTo(527.8, 28.7, 522.2, 26.5)
      ..quadraticBezierTo(516.6, 24.3, 509, 24.3)
      ..quadraticBezierTo(500.4, 24.3, 494.3, 27.3)
      ..quadraticBezierTo(488.2, 30.4, 484.8, 36.2)
      ..quadraticBezierTo(481.5, 42, 481.5, 50)
      ..quadraticBezierTo(481.5, 58, 484.8, 63.7)
      ..quadraticBezierTo(488.2, 69.5, 494.3, 72.6)
      ..quadraticBezierTo(500.4, 75.7, 509, 75.7)
      ..quadraticBezierTo(516.6, 75.7, 522.2, 73.7)
      ..quadraticBezierTo(527.8, 71.6, 531.3, 67.5)
      ..quadraticBezierTo(534.8, 63.3, 536.2, 57.5)
      ..close(),
    Path()
      ..moveTo(579.1, 22.1)
      ..lineTo(594.5, 25.3)
      ..lineTo(609.7, 22.1)
      ..lineTo(609.7, 100)
      ..lineTo(579.1, 100)
      ..close()
      ..moveTo(594.5, 17.1)
      ..quadraticBezierTo(586.7, 17.1, 581.9, 13.2)
      ..quadraticBezierTo(577.1, 9.3, 577.1, 2.8)
      ..quadraticBezierTo(577.1, -3.9, 581.9, -7.7)
      ..quadraticBezierTo(586.7, -11.6, 594.5, -11.6)
      ..quadraticBezierTo(602.5, -11.6, 607.2, -7.7)
      ..quadraticBezierTo(611.9, -3.9, 611.9, 2.8)
      ..quadraticBezierTo(611.9, 9.3, 607.2, 13.2)
      ..quadraticBezierTo(602.5, 17.1, 594.5, 17.1)
      ..close(),
    Path()
      ..moveTo(621.6, 23.6)
      ..lineTo(652.1, 23.6)
      ..lineTo(657.3, 55.2)
      ..lineTo(657.3, 100)
      ..lineTo(626.8, 100)
      ..lineTo(626.8, 50.5)
      ..close()
      ..moveTo(684.5, 21.3)
      ..quadraticBezierTo(695.7, 21.3, 703.4, 25.7)
      ..quadraticBezierTo(711.2, 30.1, 715.4, 38.2)
      ..quadraticBezierTo(719.6, 46.3, 719.6, 57.1)
      ..lineTo(719.6, 100)
      ..lineTo(688.9, 100)
      ..lineTo(688.9, 61.5)
      ..quadraticBezierTo(688.9, 54, 685, 50)
      ..quadraticBezierTo(681, 46, 673.8, 46)
      ..quadraticBezierTo(668.8, 46, 665, 48.1)
      ..quadraticBezierTo(661.3, 50.3, 659.3, 54.1)
      ..quadraticBezierTo(657.3, 58, 657.3, 63.5)
      ..lineTo(648.1, 58.7)
      ..quadraticBezierTo(649.8, 46.3, 655.1, 38)
      ..quadraticBezierTo(660.4, 29.7, 668, 25.5)
      ..quadraticBezierTo(675.6, 21.3, 684.5, 21.3)
      ..close(),
    Path()
      ..moveTo(779.7, 102.3)
      ..quadraticBezierTo(765.6, 102.3, 754.5, 97.2)
      ..quadraticBezierTo(743.5, 92.1, 737.1, 82.9)
      ..quadraticBezierTo(730.7, 73.7, 730.7, 61.5)
      ..quadraticBezierTo(730.7, 49.5, 736.9, 40.4)
      ..quadraticBezierTo(743.1, 31.3, 753.8, 26.3)
      ..quadraticBezierTo(764.5, 21.3, 777.9, 21.3)
      ..quadraticBezierTo(791.9, 21.3, 801.7, 27.1)
      ..quadraticBezierTo(811.6, 32.9, 816.9, 43.6)
      ..quadraticBezierTo(822.1, 54.3, 822.1, 68.7)
      ..lineTo(755.6, 68.7)
      ..lineTo(755.6, 53.6)
      ..lineTo(804.5, 53.6)
      ..lineTo(795.6, 58.7)
      ..quadraticBezierTo(794.9, 52.9, 792.7, 49.1)
      ..quadraticBezierTo(790.5, 45.3, 786.9, 43.3)
      ..quadraticBezierTo(783.2, 41.3, 778.1, 41.3)
      ..quadraticBezierTo(772.5, 41.3, 768.6, 43.7)
      ..quadraticBezierTo(764.7, 46.1, 762.6, 50.4)
      ..quadraticBezierTo(760.5, 54.7, 760.5, 60.1)
      ..quadraticBezierTo(760.5, 66.9, 763.5, 71.6)
      ..quadraticBezierTo(766.5, 76.3, 772.7, 78.7)
      ..quadraticBezierTo(778.8, 81.2, 787.9, 81.2)
      ..quadraticBezierTo(796.5, 81.2, 804.9, 78.9)
      ..quadraticBezierTo(813.2, 76.7, 820.1, 72.3)
      ..lineTo(820.1, 90.1)
      ..quadraticBezierTo(812, 96, 801.3, 99.1)
      ..quadraticBezierTo(790.7, 102.3, 779.7, 102.3)
      ..close(),
  ];
}

class VoltzWordmark extends StatelessWidget {
  const VoltzWordmark({super.key, required this.width, this.letterProgress});

  final double width;

  /// Abertura do app: quanto cada letra já apareceu, de 0 a 1.
  final double Function(int letter)? letterProgress;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Voltz Cine',
    child: CustomPaint(
      size: Size(width, width * VoltzWord.height / VoltzWord.width),
      painter: _WordPainter(letterProgress),
    ),
  );
}

class _WordPainter extends CustomPainter {
  const _WordPainter(this.progress);

  final double Function(int letter)? progress;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / VoltzWord.width);
    canvas.translate(0, -VoltzWord.top);
    for (final (i, letter) in VoltzWord.letters.indexed) {
      final t = progress?.call(i) ?? 1;
      if (t <= 0) continue;
      canvas.save();
      canvas.translate(0, 45 * (1 - t));
      canvas.drawPath(letter, Paint()..color = VoltzWord.colorOf(i).withValues(alpha: t));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_WordPainter old) => progress != null || old.progress != null;
}
