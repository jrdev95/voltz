/// Nomes legíveis das faixas de áudio e legenda ("Português · Dublado 5.1").
library;

/// O idioma em destaque e, embaixo, o que o arquivo diz da faixa ("Dublado 5.1").
/// Título que só repete o idioma em inglês ("Portuguese") não aparece.
({String name, String? detail}) trackLabel(String? language, String? title, String id) {
  final text = title?.trim() ?? '';
  var lang = languageName(language);
  // O código do arquivo costuma ser só "por"; o título é que diz de onde.
  if (lang == 'Português' && _brazil.hasMatch(text)) lang = 'Português (Brasil)';
  if (lang == null) return (name: text.isEmpty ? 'Faixa $id' : text, detail: null);
  final repeats =
      text.toLowerCase() == lang.toLowerCase() || (_sameAs[lang]?.contains(text.toLowerCase()) ?? false);
  return (name: lang, detail: text.isEmpty || repeats ? null : text);
}

final _brazil = RegExp(r'bra[sz]il|\bpt[-_ ]?br\b', caseSensitive: false);

const _sameAs = {
  'Português': {'portuguese', 'portugues', 'por'},
  'Português (Brasil)': {
    'brazilian portuguese',
    'brazilian',
    'portuguese (brazil)',
    'portuguese (brazilian)',
    'portuguese brazilian',
    'português brasil',
    'pt-br',
    'ptbr',
  },
  'Inglês': {'english', 'ingles', 'eng'},
  'Espanhol': {'spanish', 'español'},
  'Francês': {'french', 'français'},
  'Alemão': {'german', 'deutsch'},
  'Italiano': {'italian'},
  'Japonês': {'japanese', '日本語'},
  'Coreano': {'korean', '한국어'},
  'Chinês': {'chinese', '中文'},
};

/// A faixa em uso. Enquanto ninguém escolhe, o player guarda só "auto", e quem
/// sabe qual tocou é o mpv ([playing]).
String currentTrack(String chosen, String? playing) => chosen == 'auto' ? playing ?? chosen : chosen;

/// Código de idioma (ISO 639-1/2, como vem nos arquivos) para o nome em português.
/// Código desconhecido volta como veio; "und" (indefinido) vira null.
String? languageName(String? code) {
  if (code == null || code.isEmpty) return null;
  const names = <String, String?>{
    'por': 'Português',
    'pt': 'Português',
    'pob': 'Português (Brasil)',
    'pt-br': 'Português (Brasil)',
    'pt_br': 'Português (Brasil)',
    'eng': 'Inglês',
    'en': 'Inglês',
    'spa': 'Espanhol',
    'es': 'Espanhol',
    'fre': 'Francês',
    'fra': 'Francês',
    'fr': 'Francês',
    'ger': 'Alemão',
    'deu': 'Alemão',
    'de': 'Alemão',
    'ita': 'Italiano',
    'it': 'Italiano',
    'jpn': 'Japonês',
    'ja': 'Japonês',
    'kor': 'Coreano',
    'ko': 'Coreano',
    'chi': 'Chinês',
    'zho': 'Chinês',
    'zh': 'Chinês',
    'rus': 'Russo',
    'ru': 'Russo',
    'ara': 'Árabe',
    'ar': 'Árabe',
    'hin': 'Hindi',
    'pol': 'Polonês',
    'tur': 'Turco',
    'dut': 'Holandês',
    'nld': 'Holandês',
    'swe': 'Sueco',
    'dan': 'Dinamarquês',
    'nor': 'Norueguês',
    'fin': 'Finlandês',
    'hun': 'Húngaro',
    'ces': 'Tcheco',
    'cze': 'Tcheco',
    'ell': 'Grego',
    'gre': 'Grego',
    'ron': 'Romeno',
    'rum': 'Romeno',
    'bul': 'Búlgaro',
    'ukr': 'Ucraniano',
    'srp': 'Sérvio',
    'hrv': 'Croata',
    'bos': 'Bósnio',
    'slv': 'Esloveno',
    'lit': 'Lituano',
    'heb': 'Hebraico',
    'fas': 'Persa',
    'per': 'Persa',
    'ind': 'Indonésio',
    'und': null,
  };
  final key = code.toLowerCase();
  return names.containsKey(key) ? names[key] : code;
}
