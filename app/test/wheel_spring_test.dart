import 'package:flutter_test/flutter_test.dart';
import 'package:app/util/wheel_spring.dart';

void main() {
  test('chega ao destino sem passar dele', () {
    final s = WheelSpring(0, 100);
    var frames = 0;
    var last = 0.0;
    while (!s.done && frames < 1000) {
      s.step(1 / 60);
      expect(s.position >= last && s.position <= 100, isTrue);
      last = s.position;
      frames++;
    }
    expect(s.position, 100);
    expect(frames < 36, isTrue); // menos de 0,6 s
  });

  test('girar de novo no meio não dá tranco', () {
    final s = WheelSpring(0, 100);
    for (var i = 0; i < 5; i++) {
      s.step(1 / 60);
    }
    final before = s.velocity;
    s.target = 200;
    s.step(1 / 1000);
    expect((s.velocity - before).abs() < before * 0.3, isTrue);
  });

  test('mesmo movimento em 60 e 144 Hz', () {
    final a = WheelSpring(0, 300);
    final b = WheelSpring(0, 300);
    for (var i = 0; i < 6; i++) {
      a.step(1 / 60);
    }
    for (var i = 0; i < 12; i++) {
      b.step(1 / 120);
    }
    expect((a.position - b.position).abs() < 0.01, isTrue);
  });
}
