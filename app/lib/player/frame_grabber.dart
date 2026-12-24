import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:media_kit/ffi/ffi.dart';
import 'package:media_kit/generated/libmpv/bindings.dart';

/// Um quadro pequeno do vídeo, em BGRA.
class RawFrame {
  const RawFrame(this.pixels, this.width, this.height);

  final Uint8List pixels;
  final int width;
  final int height;
}

/// Tira quadros de qualquer ponto de um vídeo sem mexer no que está tocando.
///
/// É um segundo libmpv, sem tela, som nem legenda, que só decodifica o quadro
/// chave mais próximo do ponto pedido. Vive numa linha de execução própria: a
/// interface não espera por ele.
class FrameGrabber {
  FrameGrabber._(this._isolateDone, this._commands);

  /// Largura dos quadros; a altura acompanha a proporção do vídeo.
  static const width = 320;

  final Future<void> _isolateDone;
  final SendPort _commands;
  bool _closed = false;

  /// [libmpv]: caminho da biblioteca. [timeout]: quanto esperar por um quadro.
  static Future<FrameGrabber> start({
    required String libmpv,
    required String url,
    required Duration timeout,
  }) async {
    final ready = ReceivePort();
    final done = Completer<void>();
    final exit = RawReceivePort();
    exit.handler = (_) {
      exit.close();
      ready.close();
      done.complete();
    };
    await Isolate.spawn(
      _run,
      (ready.sendPort, libmpv, url, timeout.inMilliseconds),
      onExit: exit.sendPort,
      debugName: 'prévias',
    );
    final commands = await ready.first.catchError((_) => null);
    if (commands is! SendPort) throw StateError('libmpv indisponível para as prévias');
    return FrameGrabber._(done.future, commands);
  }

  /// O quadro perto de [at], ou `null` se não deu para ler o vídeo ali.
  /// [reopen] abre o arquivo de novo: depois de uma leitura que falhou no meio,
  /// o índice pode ter ficado pela metade.
  Future<RawFrame?> grab(Duration at, {bool reopen = false}) async {
    if (_closed) return null;
    final reply = ReceivePort();
    _commands.send((reply.sendPort, at.inMilliseconds / 1000, reopen));
    final got = await Future.any([reply.first, _isolateDone.then((_) => null)]);
    reply.close();
    if (got is! (TransferableTypedData, int, int)) return null;
    final (pixels, w, h) = got;
    return RawFrame(pixels.materialize().asUint8List(), w, h);
  }

  /// Fecha sem esperar: termina logo depois do quadro em andamento.
  Future<void> close() {
    if (!_closed) {
      _closed = true;
      _commands.send(null);
    }
    return _isolateDone;
  }

  static void _run((SendPort, String, String, int) args) {
    final (ready, libmpv, url, timeoutMs) = args;
    final decoder = _Decoder.open(libmpv, url, Duration(milliseconds: timeoutMs));
    if (decoder == null) {
      ready.send(null);
      return;
    }
    final commands = RawReceivePort();
    commands.handler = (Object? message) {
      if (message is! (SendPort, double, bool)) {
        commands.close();
        decoder.close();
        return;
      }
      final (reply, at, reopen) = message;
      final frame = decoder.grab(at, reopen: reopen);
      reply.send(
        frame == null ? null : (TransferableTypedData.fromList([frame.pixels]), frame.width, frame.height),
      );
    };
    ready.send(commands.sendPort);
  }
}

/// O libmpv em si; só é usado dentro da linha de execução das prévias.
class _Decoder {
  _Decoder(this._mpv, this._ctx, this._url, this._timeout);

  static const _options = {
    'config': 'no',
    'idle': 'yes',
    'pause': 'yes',
    'keep-open': 'yes',
    'vo': 'null',
    'ao': 'null',
    'aid': 'no',
    'sid': 'no',
    'osc': 'no',
    'load-scripts': 'no',
    'ytdl': 'no',
    // Um quadro só: o processador resolve, e o decodificador de vídeo do
    // aparelho fica livre para o que está tocando.
    'hwdec': 'no',
    'vd-lavc-threads': '1',
    'vd-lavc-fast': 'yes',
    'vd-lavc-skiploopfilter': 'all',
    'hr-seek': 'no',
    // Lê o mínimo.
    'cache': 'no',
    'demuxer-readahead-secs': '0',
    'demuxer-max-bytes': '4MiB',
    'demuxer-max-back-bytes': '0',
    'network-timeout': '10',
    // Sem isto, uma parte que ainda não foi baixada prende o player por 9 s.
    'stream-lavf-o': 'reconnect=0,reconnect_streamed=0,reconnect_delay_max=0',
  };

  /// O quadro chave pode ficar bem antes do ponto pedido, mas não tanto.
  static const _maxBefore = 60.0;
  static const _maxAfter = 5.0;

  final MPV _mpv;
  final Pointer<mpv_handle> _ctx;
  final String _url;
  final Duration _timeout;
  bool _loaded = false;

  static _Decoder? open(String libmpv, String url, Duration timeout) {
    final mpv = MPV(DynamicLibrary.open(libmpv));
    final ctx = mpv.mpv_create();
    if (ctx == nullptr) return null;
    final decoder = _Decoder(mpv, ctx, url, timeout);
    using((arena) {
      // Uma opção que esta versão do libmpv não conhece não impede o resto.
      for (final MapEntry(:key, :value) in _options.entries) {
        mpv.mpv_set_option_string(ctx, _c(key, arena), _c(value, arena));
      }
    });
    if (mpv.mpv_initialize(ctx) < 0) {
      mpv.mpv_terminate_destroy(ctx);
      return null;
    }
    return decoder;
  }

  RawFrame? grab(double at, {required bool reopen}) {
    if (!_loaded || reopen) {
      _loaded = _load(at);
      if (!_loaded) return null;
    } else {
      _drain();
      if (!_command(['seek', '$at', 'absolute+keyframes'])) return null;
      if (!_wait(mpv_event_id.MPV_EVENT_PLAYBACK_RESTART)) return null;
    }
    // Faltou dado no caminho: o player vai parar no fim do arquivo, ou fica
    // com o quadro anterior.
    final now = double.tryParse(_get('time-pos'));
    if (now == null || now < at - _maxBefore || now > at + _maxAfter) return null;
    return _screenshot();
  }

  bool _load(double at) {
    _drain();
    _set('start', '$at');
    if (!_command(['loadfile', _url])) return false;
    // O fim do arquivo anterior também é avisado; só vale o que vem depois.
    if (!_wait(mpv_event_id.MPV_EVENT_START_FILE, orEnd: false)) return false;
    if (!_wait(mpv_event_id.MPV_EVENT_PLAYBACK_RESTART)) return false;
    // Encolher já no libmpv poupa memória num 4K; se não der, `_shrink` cuida.
    final w = int.tryParse(_get('video-params/w')) ?? 0;
    final h = int.tryParse(_get('video-params/h')) ?? 0;
    if (w > FrameGrabber.width && h > 0) {
      final small = math.max(2, (FrameGrabber.width * h / w / 2).round() * 2);
      _drain();
      _set('vf', 'format=convert=yes:w=${FrameGrabber.width}:h=$small');
    }
    return true;
  }

  /// Espera um aviso do libmpv; `false` se o arquivo fechou ou demorou demais.
  bool _wait(int event, {bool orEnd = true}) {
    final clock = Stopwatch()..start();
    while (clock.elapsed < _timeout) {
      final id = _mpv.mpv_wait_event(_ctx, 0.25).ref.event_id;
      if (id == event) return true;
      if (id == mpv_event_id.MPV_EVENT_SHUTDOWN) return false;
      if (orEnd && id == mpv_event_id.MPV_EVENT_END_FILE) return _loaded = false;
    }
    return false;
  }

  void _drain() {
    while (_mpv.mpv_wait_event(_ctx, 0).ref.event_id != mpv_event_id.MPV_EVENT_NONE) {}
  }

  static Pointer<Int8> _c(String text, Arena arena) => text.toNativeUtf8(allocator: arena).cast();

  Pointer<Pointer<Int8>> _args(List<String> args, Arena arena) {
    final list = arena<Pointer<Int8>>(args.length + 1);
    for (final (i, a) in args.indexed) {
      list[i] = _c(a, arena);
    }
    list[args.length] = nullptr;
    return list;
  }

  bool _command(List<String> args) => using((a) => _mpv.mpv_command(_ctx, _args(args, a)) >= 0);

  void _set(String name, String value) =>
      using((a) => _mpv.mpv_set_property_string(_ctx, _c(name, a), _c(value, a)));

  String _get(String name) => using((a) {
    final value = _mpv.mpv_get_property_string(_ctx, _c(name, a));
    if (value == nullptr) return '';
    final text = value.cast<Utf8>().toDartString();
    _mpv.mpv_free(value.cast());
    return text;
  });

  RawFrame? _screenshot() => using((a) {
    final result = a<mpv_node>();
    if (_mpv.mpv_command_ret(_ctx, _args(['screenshot-raw', 'video'], a), result) < 0) return null;
    try {
      if (result.ref.format != mpv_format.MPV_FORMAT_NODE_MAP) return null;
      final map = result.ref.u.list.ref;
      var w = 0, h = 0, stride = 0;
      Uint8List? data;
      for (var i = 0; i < map.num; i++) {
        final value = (map.values + i).ref;
        switch (map.keys[i].cast<Utf8>().toDartString()) {
          case 'w':
            w = value.u.int64;
          case 'h':
            h = value.u.int64;
          case 'stride':
            stride = value.u.int64;
          case 'data':
            data = value.u.ba.ref.data.cast<Uint8>().asTypedList(value.u.ba.ref.size);
        }
      }
      if (data == null || w <= 0 || h <= 0 || stride < w * 4 || data.length < stride * (h - 1) + w * 4) {
        return null;
      }
      return _shrink(data, w, h, stride);
    } finally {
      _mpv.mpv_free_node_contents(result);
    }
  });

  /// Copia para a memória do Dart, no tamanho da prévia e sem transparência.
  static RawFrame _shrink(Uint8List src, int w, int h, int stride) {
    final outW = math.min(w, FrameGrabber.width);
    final outH = math.max(1, (h * outW / w).round());
    final out = Uint8List(outW * outH * 4);
    var o = 0;
    for (var y = 0; y < outH; y++) {
      final row = (y * h ~/ outH) * stride;
      for (var x = 0; x < outW; x++) {
        final p = row + (x * w ~/ outW) * 4;
        out[o++] = src[p];
        out[o++] = src[p + 1];
        out[o++] = src[p + 2];
        out[o++] = 255;
      }
    }
    return RawFrame(out, outW, outH);
  }

  void close() => _mpv.mpv_terminate_destroy(_ctx);
}
