import 'package:app/util/magnet_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('magnet com nome e trackers', () {
    final link = parsePastedLink(
      'magnet:?xt=urn:btih:DD8255ECDC7CA55FB0BBF81323D87062DB1F6D1C&dn=Big+Buck+Bunny'
      '&tr=udp%3A%2F%2Ftracker.example.org%3A1337&tr=https%3A%2F%2Ft.example.com%2Fannounce',
    )!;
    expect(link.name, 'Big Buck Bunny');
    expect(link.stream.isTorrent, isTrue);
    expect(link.stream.infoHash, 'DD8255ECDC7CA55FB0BBF81323D87062DB1F6D1C');
    expect(link.stream.sources, [
      'tracker:udp://tracker.example.org:1337',
      'tracker:https://t.example.com/announce',
    ]);
  });

  test('magnet sem nome ganha um nome curto', () {
    final link = parsePastedLink('magnet:?xt=urn:btih:dd8255ecdc7ca55fb0bbf81323d87062db1f6d1c')!;
    expect(link.name, 'Magnet dd8255ec');
  });

  test('link https direto', () {
    final link = parsePastedLink('https://cdn.example.com/videos/Meu%20Filme.mp4')!;
    expect(link.stream.isTorrent, isFalse);
    expect(link.stream.url, 'https://cdn.example.com/videos/Meu%20Filme.mp4');
    expect(link.name, 'Meu Filme.mp4');
  });

  test('texto comum é busca', () {
    expect(parsePastedLink('Duna parte dois'), isNull);
    expect(parsePastedLink('magnet:?dn=sem-hash'), isNull);
    expect(parsePastedLink('http://inseguro.example.com/a.mp4'), isNull);
  });
}
