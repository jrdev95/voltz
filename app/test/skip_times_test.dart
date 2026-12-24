import 'package:app/player/skip_times.dart';
import 'package:flutter_test/flutter_test.dart';

const _video = Duration(minutes: 45);
String _show(List<SkipTime> l) =>
    l.map((t) => '${t.kind.name} ${t.start.inSeconds}-${t.end.inSeconds}').join(', ');

void main() {
  test('capítulos do arquivo', () {
    final s = skipsFromChapters([
      (title: 'Previously on', seconds: 0),
      (title: 'Scene 1', seconds: 40),
      (title: 'Opening Credits', seconds: 200),
      (title: 'Part 2', seconds: 290),
      (title: 'Operation', seconds: 900),
      (title: 'Credits', seconds: 2600),
    ], _video);
    expect(_show(s), 'recap 0-40, intro 200-290');
  });

  test('respostas das duas bases', () {
    final a = skipsFromIntroDb({
      'intro': {'start_ms': 2500, 'end_ms': 58000},
      'recap': null,
    }, _video);
    expect(_show(a), 'intro 2-58');
    final b = skipsFromTheIntroDb({
      'recap': [
        {'start_ms': null, 'end_ms': 45000},
      ],
    }, _video);
    expect(_show(b), 'recap 0-45');
    expect(_show(mergeSkips([b, a])), 'recap 0-45, intro 2-58');
    expect(skipsFromIntroDb('oi', _video).isEmpty, true);
  });

  test('tempo absurdo não vale', () {
    expect(checkedSkip(SkipKind.intro, 0, 0, _video), null); // 0 = não tem
    expect(checkedSkip(SkipKind.intro, 0, 900000, _video), null); // 15 min
    expect(checkedSkip(SkipKind.intro, 2500000, 2560000, _video), null); // no fim
    expect(checkedSkip(SkipKind.intro, 60000, 10000, _video), null); // ao contrário
  });

  test('o botão some no último segundo', () {
    const t = SkipTime(SkipKind.intro, Duration(seconds: 10), Duration(seconds: 70));
    expect(t.contains(const Duration(seconds: 9)), false);
    expect(t.contains(const Duration(seconds: 10)), true);
    expect(t.contains(const Duration(seconds: 69)), false);
  });
}
