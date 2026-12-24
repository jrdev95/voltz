import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals, mapEquals;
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
    this.upNext = false,
  });

  final WatchTarget target;
  final catalog.StreamItem stream;
  final int positionMs;
  final int durationMs;
  final int updatedAt; // ms desde 1970

  /// O anterior terminou e este ainda não começou. [stream] é a fonte do
  /// anterior: serve de referência para escolher a deste.
  final bool upNext;

  /// "Continuar T1E3", "Assistir T1E4" (o próximo) ou "Continuar" (filme).
  String get resumeLabel {
    final t = target;
    final verb = upNext ? 'Assistir' : 'Continuar';
    return t.season == null ? verb : '$verb T${t.season}E${t.episode ?? 0}';
  }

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
    if (upNext) 'upNext': true,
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
      upNext: raw['upNext'] == true,
    );
  }
}

/// Histórico local do "Continuar assistindo", em `history.json`, e do que já foi
/// visto até o fim, em `vistos.json`, na pasta de dados do app. Só sai do
/// aparelho com a conta conectada, para o Google Drive da própria pessoa.
class WatchHistory extends ChangeNotifier {
  WatchHistory._();

  static final instance = WatchHistory._();

  /// Acima disso o vídeo conta como visto.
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
  static const minWatched = Duration(seconds: 5);

  /// Guarda o progresso.
  /// - Quase no fim (92%): conta como visto. Em séries, o lugar passa para o
  ///   episódio seguinte ([next]); sem seguinte, e em filmes, sai da lista.
  ///   [nextUnknown]: ainda não se sabe se há seguinte, então a série fica.
  /// - Entra se passou de 30 s do vídeo **ou** se assistiu pelo menos 5 s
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
    WatchTarget? next,
    bool nextUnknown = false,
  }) {
    final list = _entries ??= _load();
    final known = duration > Duration.zero;
    final finished = known && position.inMilliseconds / duration.inMilliseconds >= finishedAt;
    var changed = true;
    if (finished) changed = _markWatched(target.videoId);
    if (finished && next != null) {
      // Repete a cada 5 s até o fim dos créditos: só a primeira vez conta.
      final first = list.firstOrNull;
      if (!changed && first != null && first.upNext && first.target.videoId == next.videoId) return;
      list.removeWhere((e) => e.target.metaId == target.metaId);
      list.insert(
        0,
        WatchEntry(
          target: next,
          stream: stream,
          positionMs: 0,
          durationMs: 0,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
          upNext: true,
        ),
      );
    } else if (finished && !nextUnknown) {
      final before = list.length;
      list.removeWhere((e) => e.target.metaId == target.metaId);
      if (!changed && list.length == before) return;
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

  Map<String, int>? _watched; // vídeo → quando terminou (ms desde 1970)

  File get _watchedFile => File('${app.dataDir()}${Platform.pathSeparator}vistos.json');

  Map<String, int> _loadWatched() {
    try {
      final f = _watchedFile;
      if (!f.existsSync()) return {};
      final json = jsonDecode(f.readAsStringSync());
      if (json is! Map) return {};
      return {
        for (final e in json.entries)
          if (e.key is String && e.value is num) e.key as String: (e.value as num).toInt(),
      };
    } catch (_) {
      return {};
    }
  }

  /// Este episódio (ou filme) já foi visto até o fim?
  bool isWatched(String videoId) => (_watched ??= _loadWatched()).containsKey(videoId);

  int get watchedCount => (_watched ??= _loadWatched()).length;

  /// `true` se ainda não estava marcado.
  bool _markWatched(String videoId) {
    final all = _watched ??= _loadWatched();
    if (all.containsKey(videoId)) return false;
    all[videoId] = DateTime.now().millisecondsSinceEpoch;
    return true;
  }

  /// Marca ou desmarca na mão.
  void setWatched(Iterable<String> videoIds, bool watched) {
    final all = _watched ??= _loadWatched();
    for (final id in videoIds) {
      watched ? _markWatched(id) : all.remove(id);
    }
    notifyListeners();
    _save();
  }

  /// O episódio de [entry] foi marcado como visto: o lugar passa para [next], ou
  /// a série sai da lista se não há mais nenhum.
  void advance(WatchEntry entry, WatchTarget? next) {
    final list = _entries ??= _load();
    final i = list.indexWhere((e) => e.target.metaId == entry.target.metaId);
    if (i < 0) return;
    if (next == null) {
      list.removeAt(i);
    } else {
      list[i] = WatchEntry(
        target: next,
        stream: entry.stream,
        positionMs: 0,
        durationMs: 0,
        updatedAt: entry.updatedAt,
        upNext: true,
      );
    }
    notifyListeners();
    _save();
  }

  /// Apaga a lista toda e as marcas de visto.
  void clear() {
    (_entries ??= _load()).clear();
    _watched = {};
    notifyListeners();
    _save();
  }

  void remove(String metaId) {
    final list = _entries ??= _load();
    list.removeWhere((e) => e.target.metaId == metaId);
    notifyListeners();
    _save();
  }

  // ---------- Conta ----------

  /// Por título, como vai para os outros aparelhos.
  Map<String, Object?> historyForSync() => {for (final e in entries) e.target.metaId: e.toJson()};

  Map<String, int> watchedForSync() => Map.of(_watched ??= _loadWatched());

  /// Troca tudo pelo resultado de juntar este aparelho com os outros.
  void applySync(Object? history, Object? watched) {
    if (history is! Map || watched is! Map) return;
    final list = [for (final raw in history.values) ?WatchEntry.fromJson(raw)]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final marks = {
      for (final e in watched.entries)
        if (e.key is String && e.value is num) e.key as String: (e.value as num).toInt(),
    };
    String line(WatchEntry e) => '${e.target.videoId}|${e.positionMs}|${e.updatedAt}|${e.upNext}';
    if (listEquals(list.map(line).toList(), entries.map(line).toList()) &&
        mapEquals(marks, watchedForSync())) {
      return;
    }
    _entries = list;
    _watched = marks;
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
    if (list != null) await _put(_file, [for (final e in list) e.toJson()]);
    final watched = _watched;
    if (watched != null) await _put(_watchedFile, watched);
  }

  static Future<void> _put(File f, Object json) async {
    try {
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(json));
      await tmp.rename(f.path);
    } catch (_) {
      // Sem gravar, o histórico vale só até fechar o app.
    }
  }
}
