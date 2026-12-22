import 'package:app/util/update_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const min = Duration(minutes: 1);
  const hour = Duration(hours: 1);

  test('ao abrir: procura ao começar e ao voltar, não durante o uso', () {
    const m = UpdateMode.open;
    expect(shouldCheckUpdate(m, UpdateMoment.start, null), true);
    expect(shouldCheckUpdate(m, UpdateMoment.resume, null), true);
    expect(shouldCheckUpdate(m, UpdateMoment.resume, min * 5), true);
    expect(shouldCheckUpdate(m, UpdateMoment.resume, min ~/ 2), false);
    expect(shouldCheckUpdate(m, UpdateMoment.running, hour * 48), false);
  });

  test('durante o uso: também a cada 6 horas', () {
    const m = UpdateMode.always;
    expect(shouldCheckUpdate(m, UpdateMoment.start, null), true);
    expect(shouldCheckUpdate(m, UpdateMoment.running, hour * 5), false);
    expect(shouldCheckUpdate(m, UpdateMoment.running, hour * 6), true);
  });

  test('só quando pedir: nunca procura sozinho', () {
    for (final when in UpdateMoment.values) {
      expect(shouldCheckUpdate(UpdateMode.manual, when, null), false);
    }
  });

  test('"Depois" segura a mesma versão, não uma mais nova', () {
    expect(shouldOffer('1.0.3'), true);
    expect(shouldOffer('1.0.3', refused: '1.0.3', sinceRefused: hour), false);
    expect(shouldOffer('1.0.3', refused: '1.0.3', sinceRefused: hour * 12), true);
    expect(shouldOffer('1.0.4', refused: '1.0.3', sinceRefused: hour), true);
  });

  test('escolha guardada, com padrão para arquivo estranho', () {
    for (final m in UpdateMode.values) {
      expect(UpdateMode.parse('${m.id}\n'), m);
    }
    expect(UpdateMode.parse('???'), UpdateMode.open);
  });
}
