import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'cover_seed.dart';
import 'disk_image.dart';

/// O que os visuais tiram de uma capa: a cor principal e ela mesma bem borrada.
class CoverTint {
  const CoverTint(this.seed, this.blurred);

  /// `null` numa capa em preto e branco.
  final Color? seed;
  final ui.Image blurred;

  static final _done = <String, Future<CoverTint?>>{};
  static final _ready = <String, CoverTint>{};

  /// A de uma capa já vista, na hora: sem piscar as cores ao abrir a tela.
  static CoverTint? ready(String url) => _ready[url];

  /// `null` se a capa não abriu; aí tenta de novo na próxima vez.
  static Future<CoverTint?> of(String url) {
    if (_done.length > 24) _ready.remove(_done.keys.first);
    if (_done.length > 24) _done.remove(_done.keys.first);
    return _done[url] ??= _load(url).then((tint) {
      tint == null ? _done.remove(url) : _ready[url] = tint;
      return tint;
    });
  }

  static Future<CoverTint?> _load(String url) async {
    final small = await _open(url);
    if (small == null) return null;
    try {
      final bytes = await small.image.toByteData();
      if (bytes == null) return null;
      final seed = seedFromPixels(bytes.buffer.asUint8List());
      return CoverTint(seed == null ? null : Color(seed), await _blur(small.image));
    } catch (_) {
      return null;
    } finally {
      small.dispose();
    }
  }

  static Future<ImageInfo?> _open(String url) {
    final done = Completer<ImageInfo?>();
    final stream = ResizeImage(DiskImage(url), width: 40).resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    void finish(ImageInfo? info) {
      stream.removeListener(listener);
      done.isCompleted ? info?.dispose() : done.complete(info);
    }

    listener = ImageStreamListener((info, _) => finish(info), onError: (_, _) => finish(null));
    stream.addListener(listener);
    return done.future;
  }

  /// Borrada uma vez só, em tamanho de selo: esticada na tela, fica igual a um
  /// desfoque grande, sem o custo dele a cada quadro.
  static Future<ui.Image> _blur(ui.Image image) {
    const size = Size(48, 96);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final source = Size(image.width.toDouble(), image.height.toDouble());
    final fitted = applyBoxFit(BoxFit.cover, source, size);
    canvas.drawImageRect(
      image,
      Alignment.center.inscribe(fitted.source, Offset.zero & source),
      Offset.zero & size,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..imageFilter = ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6, tileMode: TileMode.clamp),
    );
    final picture = recorder.endRecording();
    return picture.toImage(size.width.toInt(), size.height.toInt()).whenComplete(picture.dispose);
  }
}
