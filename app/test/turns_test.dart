import 'package:app/util/disk_image.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('nunca passa do limite, e um erro não prende a fila', () async {
    final turns = Turns(3);
    var now = 0, most = 0, done = 0;
    await Future.wait([
      for (var i = 0; i < 20; i++)
        turns
            .run(() async {
              now++;
              if (now > most) most = now;
              await Future<void>.delayed(const Duration(milliseconds: 2));
              now--;
              if (i.isEven) throw StateError('falhou');
              done++;
            })
            .catchError((Object _) {}),
    ]);
    expect(most, 3);
    expect(done, 10);
    expect(now, 0);
  });

  test('o nome do arquivo é sempre o mesmo', () {
    expect(stableHash(''), 'cbf29ce484222325');
    expect(stableHash('a'), 'af63dc4c8601ec8c');
  });
}
