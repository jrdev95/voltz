import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// O que dá para pular num episódio.
enum SkipKind {
  recap('Pular resumo'),
  intro('Pular abertura');

  const SkipKind(this.label);

  final String label;
}

/// Um trecho para pular, do começo ao fim.
class SkipTime {
  const SkipTime(this.kind, this.start, this.end);

  final SkipKind kind;
  final Duration start;
  final Duration end;

  /// Perto do fim do trecho já não vale mostrar o botão.
  bool contains(Duration position) => position >= start && position < end - const Duration(seconds: 1);
}

/// Junta as origens: para cada tipo vale a primeira lista que o tiver.
List<SkipTime> mergeSkips(List<List<SkipTime>> sources) => [
  for (final kind in SkipKind.values)
    ...sources
        .map((s) => s.where((t) => t.kind == kind))
        .firstWhere((s) => s.isNotEmpty, orElse: () => const []),
];

/// Um trecho plausível, ou `null`: as bases são feitas por voluntários, e um
/// tempo errado jogaria a pessoa para o meio do episódio.
SkipTime? checkedSkip(SkipKind kind, num? startMs, num? endMs, Duration video) {
  if (endMs == null) return null;
  final start = Duration(milliseconds: (startMs ?? 0).round());
  final end = Duration(milliseconds: endMs.round());
  final length = end - start;
  final longest = Duration(minutes: kind == SkipKind.intro ? 5 : 8);
  if (start.isNegative || length < const Duration(seconds: 5) || length > longest) return null;
  // Abertura e resumo ficam na primeira metade.
  if (video > Duration.zero && end > video * 0.6) return null;
  return SkipTime(kind, start, end);
}

/// Capítulos do próprio arquivo ("Intro", "Opening", "Previously on"...). Cada um
/// vai até o começo do seguinte.
List<SkipTime> skipsFromChapters(List<({String title, double seconds})> chapters, Duration video) => [
  for (var i = 0; i + 1 < chapters.length; i++)
    if (_kindOf(chapters[i].title) case final kind?)
      ?checkedSkip(kind, chapters[i].seconds * 1000, chapters[i + 1].seconds * 1000, video),
];

final _recap = RegExp(r'\b(recap|resumo|previously|anteriormente)\b', caseSensitive: false);
final _intro = RegExp(
  r'^(op|ncop)\d*$|\b(intro|introdução|opening|abertura|title sequence|main titles?)\b',
  caseSensitive: false,
);

SkipKind? _kindOf(String title) {
  final t = title.trim();
  if (_recap.hasMatch(t)) return SkipKind.recap;
  return _intro.hasMatch(t) ? SkipKind.intro : null;
}

/// Resposta do introdb.app: um objeto por tipo, ou `null`.
List<SkipTime> skipsFromIntroDb(Object? json, Duration video) => [
  if (json is Map)
    for (final kind in SkipKind.values)
      if (json[kind.name] case final Map s) ?checkedSkip(kind, _num(s['start_ms']), _num(s['end_ms']), video),
];

/// Resposta do theintrodb.org: uma lista por tipo; começo nulo é o do vídeo.
List<SkipTime> skipsFromTheIntroDb(Object? json, Duration video) => [
  if (json is Map)
    for (final kind in SkipKind.values)
      if (json[kind.name] case final List list)
        for (final s in list)
          if (s is Map) ?checkedSkip(kind, _num(s['start_ms']), _num(s['end_ms']), video),
];

num? _num(Object? v) => v is num ? v : null;

/// Pergunta às duas bases abertas os tempos de um episódio. Só vão o código do
/// IMDb, a temporada, o episódio e a duração. Sem resposta, volta vazio: o botão
/// é um extra, nunca um erro na tela.
Future<List<SkipTime>> fetchSkips(String imdbId, int season, int episode, Duration video) async {
  if (!RegExp(r'^tt\d{7,8}$').hasMatch(imdbId) || season < 1 || episode < 1) return const [];
  final show = {'imdb_id': imdbId, 'season': '$season', 'episode': '$episode'};
  final answers = await Future.wait([
    _get(
      Uri.https('api.theintrodb.org', '/v4/media', {
        ...show,
        if (video > Duration.zero) 'duration_ms': '${video.inMilliseconds}',
      }),
    ),
    _get(Uri.https('api.introdb.app', '/segments', show)),
  ]);
  return mergeSkips([skipsFromTheIntroDb(answers[0], video), skipsFromIntroDb(answers[1], video)]);
}

Future<Object?> _get(Uri url) async {
  final http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 6)
    ..userAgent = 'VoltzCine (https://github.com/jrdev95/voltz)';
  try {
    return await () async {
      final response = await (await http.getUrl(url)).close();
      if (response.statusCode != 200) return null; // 404: ninguém marcou ainda
      final bytes = <int>[];
      await for (final part in response) {
        bytes.addAll(part);
        if (bytes.length > 256 * 1024) return null;
      }
      return jsonDecode(utf8.decode(bytes));
    }().timeout(const Duration(seconds: 10));
  } catch (_) {
    return null;
  } finally {
    http.close(force: true);
  }
}
