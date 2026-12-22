import 'dart:async';

import 'package:media_kit/media_kit.dart' show Player;

/// Mede como a reprodução foi de verdade, para o painel e para o histórico
/// de cada fonte:
/// - tempo até o primeiro quadro (desde que a tela abriu);
/// - travamentos: o vídeo parou para carregar enquanto tocava, sem ter sido
///   um avanço/volta pedido (pausas menores que 0,3 s não contam);
/// - tempo de resposta aos avanços: do pedido até voltar a tocar;
/// - tempo assistido (tocando e sem carregar).
class PlaybackMetrics {
  /// `clock` começa quando a tela do player abre: o tempo até o primeiro
  /// quadro inclui achar pares e carregar, como o usuário sente.
  PlaybackMetrics(this._player, this._clock);

  final Player _player;
  final Stopwatch _clock;
  final _subs = <StreamSubscription<Object?>>[];

  Duration? ttff;
  int stalls = 0;
  Duration stallTime = Duration.zero;
  Duration watched = Duration.zero;
  final _seekTimes = <Duration>[];

  Duration? _stallStart;
  Duration? _seekStart;
  Duration? _seekTarget;
  Duration? _lastTick;

  static const _minStall = Duration(milliseconds: 300);

  /// Começa a ouvir o player (chamar depois de abrir a mídia).
  void attach() {
    final s = _player.stream;
    _subs
      ..add(s.buffering.listen(_onBuffering))
      ..add(s.position.listen((_) => _onTick()));
  }

  void dispose() {
    for (final sub in _subs) {
      sub.cancel();
    }
  }

  void markFirstFrame() => ttff ??= _clock.elapsed;

  /// Os controles avisam antes de pedir um avanço/volta.
  void onSeekRequested(Duration target) {
    if (ttff == null) return;
    _seekStart = _clock.elapsed;
    _seekTarget = target;
    _stallStart = null; // o carregamento que vem agora é do avanço, não travamento
  }

  void _onBuffering(bool buffering) {
    if (ttff == null) return;
    final now = _clock.elapsed;
    if (buffering) {
      if (_seekStart == null && _player.state.playing) _stallStart ??= now;
      return;
    }
    final start = _stallStart;
    if (start != null && now - start >= _minStall) {
      stalls++;
      stallTime += now - start;
    }
    _stallStart = null;
    _finishSeek(now);
  }

  void _onTick() {
    final now = _clock.elapsed;
    final st = _player.state;
    if (ttff != null && st.playing && !st.buffering) {
      final last = _lastTick;
      if (last != null) {
        final delta = now - last;
        // Saltos grandes (app em segundo plano, pausa) não contam.
        if (delta < const Duration(seconds: 2)) watched += delta;
      }
      // Avanço que não precisou carregar: terminou quando a posição chegou
      // perto do destino (antes disso, os eventos ainda são da posição antiga).
      final target = _seekTarget;
      if (target != null && (st.position - target).abs() < const Duration(milliseconds: 1500)) {
        _finishSeek(now);
      }
    }
    _lastTick = now;
  }

  void _finishSeek(Duration now) {
    final start = _seekStart;
    if (start == null) return;
    _seekTimes.add(now - start);
    _seekStart = null;
    _seekTarget = null;
  }

  Duration? get seekAverage {
    if (_seekTimes.isEmpty) return null;
    final total = _seekTimes.fold<int>(0, (a, d) => a + d.inMilliseconds);
    return Duration(milliseconds: total ~/ _seekTimes.length);
  }

  /// "início 3,2 s · 1 travada" para o painel.
  String? get summary {
    final t = ttff;
    if (t == null) return null;
    final secs = (t.inMilliseconds / 1000).toStringAsFixed(1).replaceAll('.', ',');
    final stallText = switch (stalls) {
      0 => 'sem travadas',
      1 => '1 travada',
      _ => '$stalls travadas',
    };
    return 'início $secs s · $stallText';
  }
}
