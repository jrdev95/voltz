import 'package:app/player/tv_freeze.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('diz o que travou, com vírgula decimal', () {
    final text = describeFreeze(
      screenDrops: 24,
      decoderDrops: 0,
      appStops: 2,
      longestStop: const Duration(milliseconds: 1120),
      leastReady: const Duration(seconds: 35),
      megabits: 2.34,
    );
    expect(
      text,
      'perdidos: 24 na tela, 0 no decodificador  ·  app parou 2x (até 1,1 s)  ·  pronto: mín. 35 s  ·  2,3 Mb/s',
    );
  });

  test('sem travada e ainda sem medida do que está pronto', () {
    final text = describeFreeze(
      screenDrops: 0,
      decoderDrops: 0,
      appStops: 0,
      longestStop: Duration.zero,
      leastReady: null,
    );
    expect(text, 'perdidos: 0 na tela, 0 no decodificador  ·  app não parou');
  });
}
