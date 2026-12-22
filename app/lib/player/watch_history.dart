import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../src/rust/api/app.dart' as app;
import '../src/rust/api/catalog.dart' as catalog;

/// O que está sendo assistido: o título, o episódio (em séries) e o stream,
/// para o "Continuar assistindo" voltar direto ao vídeo.
class WatchTarget {
  const WatchTarget({
    required this.kind,
    required this.metaId,
    required this.videoId,
    required this.name,
    this.poster,
    this.background,
    this.logo,
    this.season,
    this.episode,
    this.episodeTitle,
  });

  final String kind;
  final String metaId; // id do título (série ou filme)
  final String videoId; // id do vídeo (episódio, ou o próprio filme)
  final String name;
  final String? poster;
  final String? background;
  final String? logo;
  final int? season;
  final int? episode;
  final String? episodeTitle;
}

/// Uma linha do "Continuar assistindo": um por título (em séries, o último
/// episódio aberto).
class WatchEntry {
  const WatchEntry({
    required this.target,
    required this.stream,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAt,
  });

  final WatchTarget target;
  final catalog.StreamItem stream;
  final int positionMs;
  final int durationMs;
  final int updatedAt; // ms desde 1970

  double get progress => durationMs <= 0 ? 0 : (positionMs / durationMs).clamp(0.0, 1.0);

  /// Título do player: "Série · T1E2".
  String get playerTitle {
    final t = target;
    return t.season != null && t.episode != null ? '${t.name} · T${t.season}E${t.episode}' : t.name;
  }

  Map<String, Object?> toJson() => {
    'kind': target.kind,
    'metaId': target.metaId,
    'videoId': target.videoId,
    'name': target.name,
    'poster': target.poster,
    'background': target.background,
    'logo': target.logo,
    'season': target.season,
    'episode': target.episode,
    'episodeTitle': target.episodeTitle,
    'stream': {
      'name': stream.name,
      'description': stream.description,
      'infoHash': stream.infoHash,
      'fileIdx': stream.fileIdx,
      'sources': stream.sources,
      'url': stream.url,
      'isTorrent': stream.isTorrent,
      'bingeGroup': stream.bingeGroup,
    },
    'positionMs': positionMs,
    'durationMs': durationMs,
    'updatedAt': updatedAt,
  };

  static WatchEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final s = raw['stream'];
    String? str(Object? v) => v is String ? v : null;
    int? integer(Object? v) => v is num ? v.toInt() : null;
    final kind = str(raw['kind']);
    final metaId = str(raw['metaId']);
    final videoId = str(raw['videoId']);
    final name = str(raw['name']);
    if (kind == null || metaId == null || videoId == null || name == null || s is! Map) return null;
    return WatchEntry(
      target: WatchTarget(
        kind: kind,
        metaId: metaId,
        videoId: videoId,
        name: name,
        poster: str(raw['poster']),
        background: str(raw['background']),
        logo: str(raw['logo']),
        season: integer(raw['season']),
        episode: integer(raw['episode']),
        episodeTitle: str(raw['episodeTitle']),
      ),
      stream: catalog.StreamItem(
        name: str(s['name']),
        description: str(s['description']),
        infoHash: str(s['infoHash']),
        fileIdx: integer(s['fileIdx']),
        sources: [
          for (final x in (s['sources'] is List ? s['sources'] as List : const []))
            if (x is String) x,
        ],
        url: str(s['url']),
        isTorrent: s['isTorrent'] == true,
        bingeGroup: str(s['bingeGroup']),
      ),
      positionMs: integer(raw['positionMs']) ?? 0,
      durationMs: integer(raw['durationMs']) ?? 0,
      updatedAt: integer(raw['updatedAt']) ?? 0,
    );
  }
}

/// Histórico local do "Continuar assistindo", em `history.json` na pasta de
/// dados do app. Nada sai do computador.
class WatchHistory extends ChangeNotifier {
  WatchHistory._();

  static final instance = WatchHistory._();

  /// Acima disso o vídeo conta como visto e sai da lista.
  static const finishedAt = 0.92;

  /// Abaixo disso (no começo do vídeo) não vale guardar.
  static const minPosition = Duration(seconds: 30);

  static const _maxEntries = 30;

  List<WatchEntry>? _entries;

  File get _file => File('${app.dataDir()}${Platform.pathSeparator}history.json');

  /// Mais recentes primeiro.
  List<WatchEntry> get entries {
    final e = _entries ??= _load();
    return List.unmodifiable(e);
  }

  List<WatchEntry> _load() {
    try {
      final f = _file;
      if (!f.existsSync()) return [];
      final json = jsonDecode(f.readAsStringSync());
      if (json is! List) return [];
      final list = [for (final raw in json) ?WatchEntry.fromJson(raw)];
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return list;
    } catch (_) {
      return [];
    }
  }

  /// Posição guardada de um vídeo, para retomar de onde parou.
  Duration? resumePosition(String videoId) {
    for (final e in entries) {
      if (e.target.videoId == videoId) return Duration(milliseconds: e.positionMs);
    }
    return null;
  }

  /// Tempo assistido que já basta para entrar na lista, mesmo no começo do vídeo.
  static const minWatched = Duration(seconds: 60);

  /// Guarda o progresso.
  /// - Quase no fim (92%): conta como visto e sai da lista.
  /// - Entra se passou de 30 s do vídeo **ou** se assistiu pelo menos 1 min
  ///   (quem volta ao começo de propósito também fica na lista).
  /// - Antes disso não mexe em nada: em especial, não apaga a entrada que já
  ///   existia (ao retomar, o vídeo passa por 0:00 antes de pular para onde parou).
  /// - Duração ainda desconhecida não impede de salvar (a barra só fica sem progresso).
  void record(
    WatchTarget target,
    catalog.StreamItem stream,
    Duration position,
    Duration duration, {
    Duration watched = Duration.zero,
  }) {
    final list = _entries ??= _load();
    final known = duration > Duration.zero;
    final finished = known && position.inMilliseconds / duration.inMilliseconds >= finishedAt;
    if (finished) {
      list.removeWhere((e) => e.target.metaId == target.metaId);
    } else if (position >= minPosition || watched >= minWatched) {
      list.removeWhere((e) => e.target.metaId == target.metaId);
      list.insert(
        0,
        WatchEntry(
          target: target,
          stream: stream,
          positionMs: position.inMilliseconds,
          durationMs: known ? duration.inMilliseconds : 0,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      if (list.length > _maxEntries) list.removeRange(_maxEntries, list.length);
    } else {
      return;
    }
    notifyListeners();
    _save();
  }

  /// Apaga a lista toda.
  void clear() {
    (_entries ??= _load()).clear();
    notifyListeners();
    _save();
  }

  void remove(String metaId) {
    final list = _entries ??= _load();
    list.removeWhere((e) => e.target.metaId == metaId);
    notifyListeners();
    _save();
  }

  /// Gravações em fila: uma de cada vez, sempre com a lista mais recente
  /// (antes, duas ao mesmo tempo podiam terminar fora de ordem e a mais velha
  /// sobrescrevia a nova).
  Future<void> _saving = Future.value();

  void _save() {
    _saving = _saving.then((_) => _write());
  }

  Future<void> _write() async {
    final list = _entries;
    if (list == null) return;
    try {
      final f = _file;
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode([for (final e in list) e.toJson()]));
      await tmp.rename(f.path);
    } catch (_) {
      // Sem gravar, o histórico vale só até fechar o app.
    }
  }
}
