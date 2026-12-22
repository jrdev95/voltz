import 'package:app/util/time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 21, 12, 0, 0);
  int ago(Duration d) => now.subtract(d).millisecondsSinceEpoch ~/ 1000;

  test('tempo relativo em português', () {
    expect(relativeTime(ago(const Duration(seconds: 10)), now: now), 'agora mesmo');
    expect(relativeTime(ago(const Duration(minutes: 5)), now: now), 'há 5 min');
    expect(relativeTime(ago(const Duration(hours: 3)), now: now), 'há 3 h');
    expect(relativeTime(ago(const Duration(days: 1)), now: now), 'há 1 dia');
    expect(relativeTime(ago(const Duration(days: 4)), now: now), 'há 4 dias');
  });

  test('data em português', () {
    expect(formatDatePt('2026-11-02T12:00:00.000Z'), '2 de nov. de 2026');
    expect(formatDatePt('2025-07-14'), '14 de jul. de 2025');
    expect(formatDatePt('2025-07-14T00:00:00.000Z'), '14 de jul. de 2025', reason: 'sem virar o dia 13');
    expect(formatDatePt('sem data'), 'sem data');
  });
}
