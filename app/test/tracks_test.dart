import 'package:app/player/tracks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('idioma em destaque e título embaixo', () {
    expect(trackLabel('pt-BR', 'Dublado 5.1', '1'), (name: 'Português (Brasil)', detail: 'Dublado 5.1'));
    expect(trackLabel('por', 'Portuguese', '1'), (name: 'Português', detail: null));
    expect(trackLabel('por', 'Portuguese (Brazil)', '1'), (name: 'Português (Brasil)', detail: null));
    expect(trackLabel('por', 'PT-BR 5.1', '1'), (name: 'Português (Brasil)', detail: 'PT-BR 5.1'));
    expect(trackLabel('por', 'European Portuguese', '1'), (name: 'Português', detail: 'European Portuguese'));
    expect(trackLabel('eng', null, '2'), (name: 'Inglês', detail: null));
  });

  test('sem idioma usa o título ou o número', () {
    expect(trackLabel('und', 'Comentários', '3'), (name: 'Comentários', detail: null));
    expect(trackLabel(null, ' ', '3'), (name: 'Faixa 3', detail: null));
  });

  test('no automático vale a faixa que o mpv escolheu', () {
    expect(currentTrack('auto', '2'), '2');
    expect(currentTrack('1', '2'), '1');
    expect(currentTrack('no', '2'), 'no');
    expect(currentTrack('auto', null), 'auto');
  });
}
