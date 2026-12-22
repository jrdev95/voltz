/// Nomes legíveis das faixas de áudio e legenda ("Português · Dublado 5.1").
library;

String trackLabel(String? language, String? title, String id) {
  final lang = languageName(language);
  final parts = [?lang, if (title != null && title.isNotEmpty && title != lang) title];
  return parts.isEmpty ? 'Faixa $id' : parts.join(' · ');
}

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
    'und': null,
  };
  final key = code.toLowerCase();
  return names.containsKey(key) ? names[key] : code;
}
