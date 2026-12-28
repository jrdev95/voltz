import 'dart:math' as math;

final _quality = RegExp(r'\b(2160p|4k|uhd|1440p|1080p|720p|576p|480p|360p)\b', caseSensitive: false);
final _size = RegExp(r'(\d+(?:[.,]\d+)?)\s?(GB|GiB|MB|MiB)\b', caseSensitive: false);

/// O que interessa do texto livre que um addon manda: "1080p" e "8,2 GB".
({String? quality, String? size}) streamFacts(String text) {
  final q = _quality.firstMatch(text)?.group(1)?.toLowerCase();
  final s = _size.firstMatch(text);
  return (
    quality: switch (q) {
      null => null,
      '2160p' || '4k' || 'uhd' => '4K',
      _ => q,
    },
    size: s == null ? null : '${s.group(1)!.replaceAll('.', ',')} ${s.group(2)![0].toUpperCase()}B',
  );
}

/// Quantos de [dots] pontos acender para esse número de seeders. Cresce rápido
/// no começo: de 5 para 50 muda muito, de 500 para 1000 quase nada.
int strengthDots(int seeders, int dots) =>
    seeders <= 0 ? 0 : (dots * math.log(seeders + 1) / math.log(301)).round().clamp(1, dots);
