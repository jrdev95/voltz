import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' show NativePlayer, Player, SubtitleTrack;

import '../src/rust/api/subtitles.dart' as api;
import '../util/app_error.dart';
import '../util/device.dart';
import 'subtitle_order.dart';

/// Procura legendas fora do vídeo (soltas no torrent e nos addons) e liga uma em
/// português quando faz falta.
class SubtitleFinder extends ChangeNotifier {
  SubtitleFinder(this._player, {required this.kind, required this.id, required this.hash}) {
    _track = _player.stream.track.listen((_) => _showPictures());
  }

  /// Título das que o app acrescenta, para não aparecerem também como sendo do arquivo.
  static const mark = 'voltz-externa';

  final Player _player;
  final String kind;
  final String id;
  final String? hash;
  late final StreamSubscription<Object?> _track;
  bool _closed = false;

  List<api.SubtitleItem> found = const [];
  bool searching = false;

  /// A que está baixando, e a última que não abriu.
  api.SubtitleItem? loading;
  api.SubtitleItem? failed;
  String? error;
  api.SubtitleItem? _chosen;

  /// A de fora que está na tela, se for uma delas.
  api.SubtitleItem? get chosen => _player.state.track.subtitle.data ? _chosen : null;

  /// Chamar com o vídeo já na tela: só então se sabe o que o arquivo tem.
  Future<void> start() async {
    if (id.isEmpty || searching) return;
    searching = true;
    _changed();
    try {
      final list = await api.findSubtitles(kind: kind, id: id, hash: hash);
      found = arrangeSubtitles(list, (s) => s.lang);
    } catch (_) {
      // Um extra: sem resposta, ficam as do arquivo.
    }
    searching = false;
    _changed();
    await auto();
  }

  /// "Automática": sem legenda em português que dê para ver, e com o áudio em
  /// outro idioma, usa a melhor encontrada fora.
  Future<void> auto() async {
    final mpv = _player.platform;
    if (_closed || mpv is! NativePlayer || _player.state.track.subtitle.id != 'auto') return;
    try {
      if (isPortuguese(await mpv.getProperty('current-tracks/audio/lang'))) return;
      final language = await mpv.getProperty('current-tracks/sub/lang');
      final codec = await mpv.getProperty('current-tracks/sub/codec');
      if (isPortuguese(language) && !_invisible(codec)) return;
    } catch (_) {
      return; // player fechando
    }
    if (_closed || _player.state.track.subtitle.id != 'auto') return;
    final inside = _player.state.tracks.subtitle.where(
      (t) => t.title != mark && isPortuguese(t.language) && !_invisible(t.codec),
    );
    if (inside.isNotEmpty) return _player.setSubtitleTrack(inside.first);
    for (final item in found.where((s) => isPortuguese(s.lang)).take(3)) {
      if (await _load(item, onlyIfAuto: true) || _closed) return;
      // A pessoa escolheu outra no meio do caminho.
      if (loading != null || _player.state.track.subtitle.id != 'auto') return;
    }
  }

  Future<void> pick(api.SubtitleItem item) => _load(item);

  Future<bool> _load(api.SubtitleItem item, {bool onlyIfAuto = false}) async {
    loading = item;
    failed = null;
    _changed();
    try {
      final text = await api.loadSubtitle(url: item.url, hash: hash, fileIdx: item.fileIdx);
      // Enquanto baixava, a pessoa pode ter escolhido outra.
      if (_closed || loading != item) return false;
      if (onlyIfAuto && _player.state.track.subtitle.id != 'auto') return true;
      _chosen = item;
      await _player.setSubtitleTrack(SubtitleTrack.data(text, title: mark, language: item.lang));
      return true;
    } catch (e) {
      if (loading == item) {
        failed = item;
        error = AppError.from(e).message;
      }
      return false;
    } finally {
      if (loading == item) loading = null;
      _changed();
    }
  }

  static bool _invisible(String? codec) => Device.isTv && isPictureSubtitle(codec);

  /// O texto quem desenha é o app, e por isso o player fica calado. Uma legenda em
  /// imagem só ele sabe desenhar.
  Future<void> _showPictures() async {
    final mpv = _player.platform;
    if (Device.isTv || mpv is! NativePlayer) return;
    // A faixa nova leva um instante para valer.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (_closed) return;
    try {
      final picture = isPictureSubtitle(await mpv.getProperty('current-tracks/sub/codec'));
      if (!_closed) await mpv.setProperty('sub-visibility', picture ? 'yes' : 'no');
    } catch (_) {
      // Player fechando.
    }
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _track.cancel();
  }
}
