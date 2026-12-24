import '../src/rust/api/catalog.dart' as api;
import '../src/rust/api/sources.dart' as sources;
import 'language_pref.dart';
import 'watch_history.dart';

/// O episódio que vem depois do que está tocando.
class NextEpisode {
  const NextEpisode({required this.target, required this.episode});

  final WatchTarget target;
  final api.Episode episode;

  String get code => 'T${episode.season ?? 0}E${episode.episode ?? 0}';

  String get title => episode.title ?? 'Episódio ${episode.episode ?? ''}';

  /// Título do player: "Série · T1E4".
  String get playerTitle => '${target.name} · $code';
}

/// Próximo episódio na ordem da série (a lista do addon vem ordenada por
/// temporada e número). Especiais (temporada 0) só entram se o atual também
/// for especial. Episódio ainda não lançado não conta.
Future<NextEpisode?> findNextEpisode(WatchTarget current) async {
  if (current.season == null || current.episode == null) return null;
  final meta = await api.meta(kind: current.kind, id: current.metaId);
  final videos = meta.videos;
  var index = videos.indexWhere((v) => v.id == current.videoId);
  if (index < 0) {
    index = videos.indexWhere((v) => v.season == current.season && v.episode == current.episode);
  }
  if (index < 0) return null;
  final now = DateTime.now();
  for (final v in videos.skip(index + 1)) {
    if ((v.season ?? 0) == 0 && current.season != 0) continue;
    final released = v.released == null ? null : DateTime.tryParse(v.released!);
    if (released != null && released.isAfter(now)) return null;
    return NextEpisode(
      episode: v,
      target: WatchTarget(
        kind: current.kind,
        metaId: current.metaId,
        videoId: v.id,
        name: current.name,
        poster: current.poster,
        background: current.background,
        logo: current.logo,
        season: v.season,
        episode: v.episode,
        episodeTitle: v.title,
      ),
    );
  }
  return null;
}

/// Escolhe a fonte de [target], o episódio seguinte ao que tocou em [current]:
/// 1. a do mesmo lançamento (`bingeGroup` igual): mesma qualidade e idioma;
/// 2. se a atual era link direto, o primeiro link direto;
/// 3. senão, o torrent com a melhor nota da seleção inteligente (entre os
///    dublados / com áudio em português, se houver e a preferência pedir);
/// 4. sem nota, o primeiro da lista.
Future<api.StreamItem?> pickStreamFor(
  WatchTarget target,
  api.StreamItem current, {
  bool preferPt = true,
}) async {
  final groups = await api.streams(kind: target.kind, id: target.videoId);
  final all = groups.expand((g) => g.streams).toList();
  if (all.isEmpty) return null;

  final binge = current.bingeGroup;
  if (binge != null) {
    for (final s in all) {
      if (s.bingeGroup == binge) return s;
    }
  }
  if (!current.isTorrent) {
    for (final s in all) {
      if (!s.isTorrent && s.url != null) return s;
    }
  }
  var torrents = all.where((s) => s.isTorrent && s.infoHash != null).toList();
  // Estava dublado (ou a preferência pede): continua dublado se houver opção.
  if (preferPt || ptAudioOfStream(current) == PtAudio.yes) {
    final pt = torrents.where((s) => ptAudioOfStream(s) == PtAudio.yes).toList();
    if (pt.isNotEmpty) torrents = pt;
  }
  if (torrents.isNotEmpty) {
    try {
      final ranks = await sources.rankSources(
        items: [
          for (final s in torrents)
            sources.SourceInput(
              infoHash: s.infoHash!,
              sources: s.sources,
              text: '${s.name ?? ''}\n${s.description ?? ''}',
            ),
        ],
      );
      var best = 0;
      for (var i = 1; i < ranks.length; i++) {
        if (ranks[i].score > ranks[best].score) best = i;
      }
      return torrents[best];
    } catch (_) {
      return torrents.first;
    }
  }
  return all.first;
}
