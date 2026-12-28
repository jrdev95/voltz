import 'package:app/util/stream_facts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('qualidade e tamanho do texto do addon', () {
    final f = streamFacts('Torrentio\n1080p Filme.2024.1080p.WEB-DL\n👤 214 💾 8.2 GB ⚙️ site');
    expect(f.quality, '1080p');
    expect(f.size, '8,2 GB');
  });

  test('2160p, UHD e 4k viram 4K', () {
    for (final t in ['Filme 2160p HDR', 'Filme UHD BluRay', 'addon 4k']) {
      expect(streamFacts(t).quality, '4K');
    }
  });

  test('sem informação, sem invenção', () {
    final f = streamFacts('Assistir agora');
    expect(f.quality, null);
    expect(f.size, null);
    expect(streamFacts('Filme 700 MiB').size, '700 MB');
  });

  test('pontos de força: nenhum sem seeders, todos com muitos', () {
    expect(strengthDots(0, 18), 0);
    expect(strengthDots(-1, 18), 0);
    expect(strengthDots(1, 18), greaterThan(0));
    expect(strengthDots(5000, 18), 18);
    expect(strengthDots(60, 18), greaterThan(strengthDots(10, 18)));
  });
}
