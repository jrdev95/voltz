import 'package:app/player/subtitle_order.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('jeitos de escrever português', () {
    for (final c in ['pob', 'pt-BR', 'pt_br', 'ptbr', 'Portuguese (Brazil)', 'Português Brasil']) {
      expect(subtitleLanguage(c), 'pob');
    }
    for (final c in ['por', 'pt', 'pt-PT', 'Portuguese']) {
      expect(subtitleLanguage(c), 'por');
    }
    expect(isPortuguese('pol'), false);
    expect(isPortuguese(null), false);
  });

  test('português na frente, e poucas dos outros', () {
    final all = [for (var i = 0; i < 9; i++) 'fre', 'eng', 'por', 'pob', '', 'ara', 'pt-BR'];
    expect(arrangeSubtitles(all, (s) => s).join(','), 'pob,pt-BR,por,eng,,ara,fre,fre');
  });
}
