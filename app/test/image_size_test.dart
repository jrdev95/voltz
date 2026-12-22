import 'package:app/util/image_size.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('nunca menor que o espaço na tela, nem muito maior', () {
    for (var px = 130.0; px < 4000; px += 7) {
      final size = decodeSize(px);
      expect(size >= px - 1, true);
      expect(size <= px * 1.42 + 1, true);
    }
  });

  test('degraus: pequenas mudanças não abrem de novo', () {
    expect(decodeSize(20), 128);
    expect(decodeSize(256), 256);
    expect(decodeSize(280), decodeSize(300));
    expect(decodeSize(1916), 2048);
  });
}
