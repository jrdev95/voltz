/// Separa as novidades de uma versão por aparelho, sem deixar nenhuma de fora.
///
/// Uma por linha, com ou sem traço; "TV: ..." no começo diz de onde ela é.
/// As sem aparelho vêm primeiro, com o nome vazio.
List<(String, List<String>)> groupNotes(String notes) {
  const devices = {
    'tv': 'TV',
    'pc': 'PC',
    'windows': 'Windows',
    'linux': 'Linux',
    'celular': 'Celular',
    'android': 'Android',
    'tablets e emuladores': 'Tablets e emuladores',
    'tablets': 'Tablets',
    'emuladores': 'Emuladores',
  };
  final groups = <String, List<String>>{'': []};
  for (final raw in notes.split('\n')) {
    var line = raw.trim().replaceFirst(RegExp(r'^[-*•]\s*'), '');
    if (line.isEmpty) continue;
    var group = '';
    final colon = line.indexOf(':');
    final device = colon < 0 ? null : devices[line.substring(0, colon).trim().toLowerCase()];
    if (device != null) {
      group = device;
      line = line.substring(colon + 1).trim();
      if (line.isEmpty) continue;
      line = line[0].toUpperCase() + line.substring(1);
    }
    groups.putIfAbsent(group, () => []).add(line);
  }
  return [
    for (final e in groups.entries)
      if (e.value.isNotEmpty) (e.key, e.value),
  ];
}
