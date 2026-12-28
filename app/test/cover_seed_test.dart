import 'dart:typed_data';

import 'package:app/util/cover_seed.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _pixels(List<(int, int)> colors) => Uint8List.fromList([
  for (final (rgb, times) in colors)
    for (var i = 0; i < times; i++) ...[rgb >> 16 & 255, rgb >> 8 & 255, rgb & 255, 255],
]);

void main() {
  test('a cor viva ganha do fundo preto e do branco', () {
    final seed = seedFromPixels(_pixels([(0x050505, 600), (0xF0F0F0, 200), (0xD84020, 200)]));
    expect(seed, 0xFFD84020);
  });

  test('entre duas cores, a que ocupa mais espaço', () {
    final seed = seedFromPixels(_pixels([(0x2050D0, 700), (0xD02020, 200)]))!;
    expect((seed & 255) > (seed >> 16 & 255), true);
  });

  test('capa em preto e branco não tem cor', () {
    expect(seedFromPixels(_pixels([(0x101010, 300), (0x808080, 300), (0xFAFAFA, 300)])), null);
  });

  test('vazia ou transparente não quebra', () {
    expect(seedFromPixels(Uint8List(0)), null);
    expect(seedFromPixels(Uint8List(400)), null);
  });
}
