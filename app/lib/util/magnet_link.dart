import '../src/rust/api/catalog.dart' as catalog;

/// Resultado de um link colado na busca.
class PastedLink {
  const PastedLink(this.stream, this.name);

  final catalog.StreamItem stream;
  final String name;
}

/// Reconhece um magnet (`magnet:?xt=urn:btih:...`) ou um link direto de vídeo
/// (https). Qualquer outra coisa é busca por nome e volta `null`.
/// O infoHash é validado de verdade no core (hex ou base32).
PastedLink? parsePastedLink(String input) {
  final text = input.trim();
  if (text.toLowerCase().startsWith('magnet:?')) {
    final params = text.substring(8).split('&');
    String? hash;
    String? name;
    final sources = <String>[];
    for (final p in params) {
      final eq = p.indexOf('=');
      if (eq <= 0) continue;
      final key = p.substring(0, eq).toLowerCase();
      String value;
      try {
        value = Uri.decodeQueryComponent(p.substring(eq + 1));
      } catch (_) {
        continue; // parâmetro malformado: ignora só ele
      }
      if (key == 'xt' && value.toLowerCase().startsWith('urn:btih:')) {
        hash = value.substring(9);
      } else if (key == 'dn') {
        name = value;
      } else if (key == 'tr') {
        sources.add('tracker:$value');
      }
    }
    if (hash == null || hash.isEmpty) return null;
    final title = (name == null || name.isEmpty)
        ? 'Magnet ${hash.substring(0, hash.length.clamp(0, 8))}'
        : name;
    return PastedLink(
      catalog.StreamItem(name: title, infoHash: hash, sources: sources, isTorrent: true),
      title,
    );
  }
  final uri = Uri.tryParse(text);
  if (uri != null && uri.scheme == 'https' && uri.host.isNotEmpty && !text.contains(' ')) {
    var last = uri.pathSegments.isEmpty ? uri.host : uri.pathSegments.last;
    try {
      last = Uri.decodeComponent(last);
    } catch (_) {
      // nome com % inválido: mostra como veio
    }
    return PastedLink(catalog.StreamItem(name: last, url: text, sources: const [], isTorrent: false), last);
  }
  return null;
}
