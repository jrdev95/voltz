import '../src/rust/api/catalog.dart' as catalog;

/// Quanto um stream indica ter áudio em português, pelo texto do addon.
enum PtAudio {
  /// Dublado / nacional / PT-BR, ou áudio duplo com português.
  yes,

  /// Português aparece, mas pode ser só legenda (bandeira na lista de idiomas).
  maybe,

  /// Nada indica português.
  no,
}

// Regras (sem diferenciar maiúsculas):
// - "dublado", "dub pt", "nacional", "pt-br"/"ptbr"/"pt_br", "português"
//   ("portugues", "portuguese") => áudio em português.
// - "dual" (como palavra: "DUAL 5.1", "DUAL-BiOMA", "Dual Audio") é a marca
//   dos lançamentos brasileiros com dois áudios. Sozinho pode ser inglês +
//   japonês (anime), então só conta como português junto de outro sinal:
//   bandeira 🇧🇷/🇵🇹, "bra", "por" ou "multi" ("br" e "pt" sozinhos não: são
//   BluRay e "parte" com frequência).
// - Só a bandeira 🇧🇷/🇵🇹 na lista de idiomas => talvez (muitas vezes é legenda).
final _strong = RegExp(
  r'dublad[oa]|\bdub\b.*\b(pt|br)\b|\bnacional\b|\bpt[-_ ]?br\b|portugu[eê]s|portuguese',
  caseSensitive: false,
);
final _dual = RegExp(r'\bdual\b', caseSensitive: false);
final _ptHint = RegExp(r'\b(bra|por|multi)\b', caseSensitive: false);
const _flagBr = '🇧🇷';
const _flagPt = '🇵🇹';

PtAudio ptAudioOf(String text) {
  if (_strong.hasMatch(text)) return PtAudio.yes;
  final flag = text.contains(_flagBr) || text.contains(_flagPt);
  if (_dual.hasMatch(text) && (flag || _ptHint.hasMatch(text))) return PtAudio.yes;
  if (flag) return PtAudio.maybe;
  return PtAudio.no;
}

PtAudio ptAudioOfStream(catalog.StreamItem s) => ptAudioOf('${s.name ?? ''}\n${s.description ?? ''}');

/// Idiomas do mpv para escolher sozinho a faixa de áudio/legenda em português.
const ptLanguages = 'pt-BR,pt_BR,pob,pt,por';
