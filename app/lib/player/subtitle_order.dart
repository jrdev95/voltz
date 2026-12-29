/// Junta as várias formas de escrever um idioma: "pob", "pt-BR", "Portuguese (BR)".
String subtitleLanguage(String code) {
  final c = code.trim().toLowerCase();
  final brazil = c.contains('bra') && c.contains('port') || RegExp(r'^pt[-_ ]?br$').hasMatch(c);
  if (brazil || c == 'pob') return 'pob';
  if (c == 'pt' || c == 'por' || c.startsWith('pt-') || c.startsWith('portug')) return 'por';
  if (c == 'en' || c == 'eng' || c.startsWith('en-') || c.startsWith('english')) return 'eng';
  if (c == 'es' || c == 'spa' || c.startsWith('es-') || c.startsWith('spanish')) return 'spa';
  return c;
}

bool isPortuguese(String? code) {
  final c = subtitleLanguage(code ?? '');
  return c == 'pob' || c == 'por';
}

/// Legendas em imagem (Blu-ray, DVD). O app desenha texto; estas quem desenha é
/// a saída de vídeo, e a direta da TV não sabe.
bool isPictureSubtitle(String? codec) => const {
  'hdmv_pgs_subtitle',
  'dvd_subtitle',
  'dvb_subtitle',
  'xsub',
  'hdmv_pgs',
  'pgssub',
  'dvdsub',
  'dvbsub',
}.contains(codec);

/// Português primeiro, depois inglês, espanhol e o resto, com um limite por
/// idioma: um filme famoso tem centenas. A ordem de quem respondeu é mantida.
List<T> arrangeSubtitles<T>(List<T> found, String Function(T) language) {
  const order = ['pob', 'por', 'eng', 'spa', ''];
  const limits = {'pob': 10, 'por': 6, 'eng': 6, 'spa': 4, '': 4};
  final byLanguage = <String, List<T>>{};
  for (final item in found) {
    final code = subtitleLanguage(language(item));
    final list = byLanguage[code] ??= [];
    if (list.length < (limits[code] ?? 2)) list.add(item);
  }
  final rest = byLanguage.keys.where((c) => !order.contains(c)).toList()..sort();
  return [
    for (final code in [...order, ...rest]) ...?byLanguage[code],
  ];
}
