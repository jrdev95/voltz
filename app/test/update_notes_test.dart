import 'package:app/util/update_notes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('agrupa por aparelho e não perde nenhuma novidade', () {
    final g = groupNotes(
      '- TV: menu em cima\n- Logo enchendo\r\n\n* PC: aviso novo\n- tv: busca no centro\n',
    );
    expect(g.length, 3);
    expect(g[0].$1, '');
    expect(g[0].$2.join('|'), 'Logo enchendo');
    expect(g[1].$1, 'TV');
    expect(g[1].$2.join('|'), 'Menu em cima|Busca no centro');
    expect(g[2].$1, 'PC');
  });

  test('tablets e emuladores têm grupo próprio', () {
    final g = groupNotes('- Áudio marcado\n- Tablets e emuladores: mesmo visual do computador');
    expect(g[1].$1, 'Tablets e emuladores');
    expect(g[1].$2.single, 'Mesmo visual do computador');
  });

  test('dois-pontos no meio da frase não viram aparelho', () {
    final g = groupNotes('Correções: legenda e áudio');
    expect(g.single.$1, '');
    expect(g.single.$2.single, 'Correções: legenda e áudio');
  });

  test('sem novidades', () => expect(groupNotes(' \n').isEmpty, true));
}
