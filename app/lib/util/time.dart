/// "agora mesmo", "há 5 min", "há 3 h", "há 2 dias" a partir de segundos Unix (UTC).
String relativeTime(int unixSeconds, {DateTime? now}) {
  final then = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000, isUtc: true);
  final diff = (now ?? DateTime.now().toUtc()).difference(then);
  if (diff.inSeconds < 60) return 'agora mesmo';
  if (diff.inMinutes < 60) return 'há ${diff.inMinutes} min';
  if (diff.inHours < 24) return 'há ${diff.inHours} h';
  final days = diff.inDays;
  return days == 1 ? 'há 1 dia' : 'há $days dias';
}

const _monthsPt = [
  'jan.',
  'fev.',
  'mar.',
  'abr.',
  'mai.',
  'jun.',
  'jul.',
  'ago.',
  'set.',
  'out.',
  'nov.',
  'dez.',
];

/// "2026-11-02T..." → "2 de nov. de 2026". Texto que não é data volta como veio.
String formatDatePt(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  // Sem converter para o fuso local: os addons mandam a data de estreia como
  // meia-noite UTC, e em Brasília ela viraria o dia anterior.
  return '${d.day} de ${_monthsPt[d.month - 1]} de ${d.year}';
}
