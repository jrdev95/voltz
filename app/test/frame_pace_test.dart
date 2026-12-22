import 'package:app/util/frame_pace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// Quadros desenhados em um segundo, com o monitor variando até 1 ms.
  int drawn(double hertz) {
    var n = 0;
    var last = Duration.zero;
    for (var i = 1; i <= hertz; i++) {
      final jitter = i % 3 == 0 ? 500 : (i % 3 == 1 ? -500 : 0);
      final now = Duration(microseconds: (i * 1000000 / hertz).round() + jitter);
      if (!timeForFrame(now - last, hertz)) continue;
      last = now;
      n++;
    }
    return n;
  }

  test('monitores comuns não mudam', () {
    expect(drawn(60), 60);
    expect(drawn(75), 75);
    expect(drawn(100), 100);
  });

  test('monitores rápidos ficam perto de 72, em passos iguais', () {
    expect(drawn(120), 60);
    expect(drawn(144), 72);
    expect(drawn(165), 82);
    expect(drawn(240), 80);
  });
}
