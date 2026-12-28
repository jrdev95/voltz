import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
// O caminho do libmpv que o media_kit já achou; ele não o expõe de outro jeito.
// ignore: implementation_imports
import 'package:media_kit/src/player/native/core/native_library.dart';

import '../src/rust/api/player.dart' as engine;
import '../util/device.dart';
import 'frame_grabber.dart';

/// O que a prévia mostra agora.
class PreviewShot {
  const PreviewShot({this.image, this.loading = false});

  /// Quadro do ponto pedido, ou o anterior enquanto [loading].
  final ui.Image? image;
  final bool loading;

  static const none = PreviewShot();
}

/// Imagens da barra de tempo: o quadro do ponto onde está o mouse, o dedo ou o
/// controle da TV.
///
/// O que já foi baixado aparece na hora. Num torrent, a parte que falta só é
/// buscada se o ponteiro parar nela e o vídeo tiver folga para continuar.
class FramePreview {
  FramePreview({required String url, this.torrent, required this.canFetch})
    : _url = torrent == null ? url : '$url?preview';

  /// Reprodução no motor; `null` num link direto.
  final String? torrent;

  /// O vídeo tem folga para dividir a internet com a prévia?
  final bool Function() canFetch;

  final String _url;

  ValueListenable<PreviewShot> get shot => _shot;
  final _shot = ValueNotifier(PreviewShot.none);

  /// Parado num ponto que falta por este tempo, ele é buscado.
  static const _rest = Duration(milliseconds: 300);

  /// Sem uso, o decodificador fecha: num 4K ele ocupa bastante memória.
  static final _idle = Duration(seconds: Device.isTv ? 4 : 15);
  static const _maxFetches = 6;
  static final _maxCached = Device.isTv ? 20 : 60;

  /// Um aparelho que leva mais do que isto por quadro não dá conta.
  static const _tooSlow = Duration(seconds: 3);

  final _cache = <int, ui.Image>{}; // por trecho, do mais antigo ao mais novo
  FrameGrabber? _grabber;
  Timer? _idleTimer;
  int _step = 10; // segundos por trecho
  int? _wanted;
  bool _busy = false;
  bool _closed = false;
  int _slow = 0;

  bool get _off => _closed || _slow >= 2;

  /// Mostra o quadro de [at]. Chamar a cada movimento é barato.
  void show(Duration at, Duration total) {
    if (_off || total <= Duration.zero) return;
    _idleTimer?.cancel();
    _step = total > const Duration(minutes: 40) ? 10 : 5;
    final wanted = at.inSeconds ~/ _step;
    if (wanted == _wanted) return;
    _wanted = wanted;
    final ready = _cache[wanted];
    _shot.value = ready != null
        ? PreviewShot(image: ready)
        : PreviewShot(image: _shot.value.image, loading: true);
    if (torrent != null) engine.previewClear().ignore(); // larga a busca do ponto anterior
    if (ready == null) _work();
  }

  void hide() {
    if (_wanted == null) return;
    _wanted = null;
    _shot.value = PreviewShot.none;
    if (_closed) return;
    if (torrent != null) engine.previewClear().ignore();
    _closeWhenIdle();
  }

  void _closeWhenIdle() {
    _idleTimer?.cancel();
    _idleTimer = Timer(_idle, _closeGrabber);
  }

  /// Um quadro por vez, sempre o do último ponto pedido.
  Future<void> _work() async {
    if (_busy) return;
    _busy = true;
    try {
      while (!_off) {
        final at = _wanted;
        if (at == null || _cache.containsKey(at)) break;
        final image = await _frame(at);
        if (_closed) {
          image?.dispose();
          break;
        }
        if (image != null) _keep(at, image);
        if (_wanted != at) continue; // já é outro ponto
        _shot.value = PreviewShot(image: image);
        break;
      }
      if (_off) _shot.value = PreviewShot.none;
    } catch (e) {
      debugPrint('prévia: $e');
      _slow = 2; // sem libmpv para isto: fica só o tempo
      _shot.value = PreviewShot.none;
    } finally {
      _busy = false;
      if (_wanted == null && !_closed) _closeWhenIdle();
    }
  }

  Future<ui.Image?> _frame(int at) async {
    bool changed() => _closed || _wanted != at;
    final point = Duration(seconds: at * _step + _step ~/ 2);
    final hash = torrent;
    if (hash == null) {
      // Link direto: cada quadro é um pedido ao site, então espera parar.
      await Future<void>.delayed(_rest);
      return changed() ? null : _toImage(await _grab(point));
    }
    for (var fetches = 0; !changed(); fetches++) {
      await engine.previewClear();
      final frame = await _grab(point, reopen: fetches > 0);
      if (!await engine.previewMissed()) return _toImage(frame);
      if (fetches == _maxFetches) return null;
      if (fetches == 0) await Future<void>.delayed(_rest);
      while (!changed() && !canFetch()) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (changed() || !await engine.previewFetch(hash: hash)) return null;
    }
    return null;
  }

  Future<RawFrame?> _grab(Duration at, {bool reopen = false}) async {
    final grabber = _grabber ??= await FrameGrabber.start(
      libmpv: NativeLibrary.path,
      url: _url,
      timeout: Duration(seconds: torrent == null ? 10 : 5),
    );
    if (_closed) {
      _closeGrabber();
      return null;
    }
    final clock = Stopwatch()..start();
    final frame = await grabber.grab(at, reopen: reopen);
    // Num link direto a demora pode ser da internet, não do aparelho.
    if (torrent != null) _slow = clock.elapsed > _tooSlow ? _slow + 1 : 0;
    return frame;
  }

  static Future<ui.Image?> _toImage(RawFrame? frame) {
    if (frame == null) return Future.value();
    final done = Completer<ui.Image?>();
    ui.decodeImageFromPixels(frame.pixels, frame.width, frame.height, ui.PixelFormat.bgra8888, done.complete);
    return done.future;
  }

  void _keep(int at, ui.Image image) {
    _cache[at] = image;
    if (_cache.length <= _maxCached) return;
    for (final old in _cache.keys.toList()) {
      if (old == at || identical(_cache[old], _shot.value.image)) continue;
      _cache.remove(old)!.dispose();
      break;
    }
  }

  void _closeGrabber() {
    if (_busy && !_closed) return; // ainda num quadro: `_work` marca de novo
    _grabber?.close().ignore();
    _grabber = null;
  }

  /// Fecha junto com o vídeo, antes de o torrent ser apagado.
  void close() {
    if (_closed) return;
    _closed = true;
    _wanted = null;
    _idleTimer?.cancel();
    _shot.value = PreviewShot.none;
    _closeGrabber();
    // As imagens podem estar no último desenho da tela.
    final images = _cache.values.toList();
    _cache.clear();
    Timer(const Duration(seconds: 1), () {
      for (final image in images) {
        image.dispose();
      }
    });
  }
}
