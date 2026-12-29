import 'dart:async';

import 'package:media_kit/media_kit.dart' show NativePlayer, Player;

/// TV: por que a imagem parou enquanto o som seguiu. Junta três medidas, uma
/// para cada culpado possível: o vídeo que falta chegar, o decodificador que
/// não acompanha e o próprio app travado.
class FreezeWatch {
  FreezeWatch(this._player) {
    var last = _clock.elapsed;
    // Um relógio que atrasa mostra que o app ficou parado nesse tempo.
    _beat = Timer.periodic(_step, (_) {
      final now = _clock.elapsed;
      final late = now - last - _step;
      last = now;
      if (late >= _notable) {
        appStops++;
        if (late > longestStop) longestStop = late;
      }
      _trackReady();
    });
  }

  static const _step = Duration(milliseconds: 250);
  static const _notable = Duration(milliseconds: 300);

  /// O começo é sempre com pouco vídeo pronto: não conta.
  static const _warmUp = Duration(seconds: 20);

  final Player _player;
  final _clock = Stopwatch()..start();
  late final Timer _beat;
  Duration? _playingSince;

  int appStops = 0;
  Duration longestStop = Duration.zero;
  Duration? leastReady;

  void _trackReady() {
    final st = _player.state;
    if (!st.playing || st.buffering) {
      _playingSince = null;
      return;
    }
    final since = _playingSince ??= _clock.elapsed;
    // No fim do vídeo não há mais o que adiantar.
    if (_clock.elapsed - since < _warmUp || st.duration - st.position < const Duration(minutes: 2)) return;
    final ready = st.buffer - st.position;
    if (ready.isNegative) return;
    if (leastReady == null || ready < leastReady!) leastReady = ready;
  }

  /// Pergunta ao player, o que pode custar um instante: só com os controles
  /// na tela.
  Future<String?> report() async {
    final mpv = _player.platform;
    if (mpv is! NativePlayer) return null;
    final screen = int.tryParse(await mpv.getProperty('frame-drop-count')) ?? 0;
    final decoder = int.tryParse(await mpv.getProperty('decoder-frame-drop-count')) ?? 0;
    final size = double.tryParse(await mpv.getProperty('file-size')) ?? 0;
    final seconds = _player.state.duration.inSeconds;
    return describeFreeze(
      megabits: size > 0 && seconds > 0 ? size * 8 / seconds / 1e6 : null,
      screenDrops: screen,
      decoderDrops: decoder,
      appStops: appStops,
      longestStop: longestStop,
      leastReady: leastReady,
    );
  }

  void dispose() => _beat.cancel();
}

/// "perdidos: 24 na tela, 0 no decodificador · app parou 2x (até 1,1 s) · pronto: mín. 35 s".
String describeFreeze({
  required int screenDrops,
  required int decoderDrops,
  required int appStops,
  required Duration longestStop,
  required Duration? leastReady,

  /// Média do arquivo inteiro: pouca para a resolução dá quadriculado na imagem.
  double? megabits,
}) => [
  'perdidos: $screenDrops na tela, $decoderDrops no decodificador',
  appStops == 0
      ? 'app não parou'
      : 'app parou ${appStops}x (até ${(longestStop.inMilliseconds / 1000).toStringAsFixed(1).replaceAll('.', ',')} s)',
  if (leastReady != null) 'pronto: mín. ${leastReady.inSeconds} s',
  if (megabits != null) '${megabits.toStringAsFixed(1).replaceAll('.', ',')} Mb/s',
].join('  ·  ');
