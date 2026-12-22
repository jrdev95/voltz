import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../src/rust/api/app.dart' as core;
import 'device.dart';

/// Imagem da internet guardada no aparelho. O Flutter só guarda na memória:
/// sem isto, cada abertura do app baixaria todas as capas de novo.
@immutable
class DiskImage extends ImageProvider<DiskImage> {
  const DiskImage(this.url);

  final String url;

  static const _maxAge = Duration(days: 30);
  static const _maxBytes = 16 << 20; // por imagem
  static final _folder = Directory('${core.dataDir()}${Platform.pathSeparator}imagens');
  static final _http = HttpClient()
    ..autoUncompress = false
    ..connectionTimeout = const Duration(seconds: 15);
  static Future<void>? _ready;

  @override
  Future<DiskImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(DiskImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(key, decode), scale: 1, debugLabel: url);

  Future<ui.Codec> _load(DiskImage key, ImageDecoderCallback decode) async {
    try {
      return await _turns.run(() async {
        await (_ready ??= _prepare());
        final file = File('${_folder.path}${Platform.pathSeparator}${stableHash(url)}');
        final saved = await _read(file);
        if (saved != null) {
          try {
            return await decode(await ui.ImmutableBuffer.fromUint8List(saved));
          } catch (_) {
            // Gravada pela metade: baixa de novo.
          }
        }
        final bytes = await _download();
        final codec = await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
        unawaited(_write(file, bytes));
        return codec;
      });
    } catch (_) {
      // Tenta de novo da próxima vez que a imagem aparecer.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  static Future<Uint8List?> _read(File file) async {
    try {
      final age = DateTime.now().difference(await file.lastModified());
      return age > _maxAge ? null : await file.readAsBytes();
    } on FileSystemException {
      return null;
    }
  }

  Future<Uint8List> _download() async {
    final request = await _http.getUrl(Uri.parse(url));
    final response = await request.close().timeout(const Duration(seconds: 30));
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw HttpException('HTTP ${response.statusCode}');
    }
    if (response.contentLength > _maxBytes) throw const HttpException('imagem grande demais');
    return consolidateHttpClientResponseBytes(
      response,
      onBytesReceived: (done, _) {
        if (done > _maxBytes) throw const HttpException('imagem grande demais');
      },
    ).timeout(const Duration(seconds: 60));
  }

  /// Nome final só depois de gravar tudo. Sem espaço ou permissão, segue sem.
  static Future<void> _write(File file, Uint8List bytes) async {
    try {
      final part = File('${file.path}.part');
      await part.writeAsBytes(bytes);
      await part.rename(file.path);
    } on FileSystemException {
      return;
    }
  }

  /// Uma vez por abertura: cria a pasta e tira as mais antigas se passou do
  /// limite (menor na TV, que tem pouco espaço).
  static Future<void> _prepare() async {
    try {
      await _folder.create(recursive: true);
      unawaited(_trim(Device.isTv ? 60 << 20 : 200 << 20).catchError((Object _) {}));
    } on FileSystemException {
      return;
    }
  }

  static Future<void> _trim(int limit) async {
    final files = <(File, FileStat)>[];
    var total = 0;
    await for (final f in _folder.list()) {
      if (f is! File) continue;
      final stat = await f.stat();
      files.add((f, stat));
      total += stat.size;
    }
    if (total <= limit) return;
    files.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
    for (final (file, stat) in files) {
      if (total <= limit * 0.7) break;
      await file.delete();
      total -= stat.size;
    }
  }

  @override
  bool operator ==(Object other) => other is DiskImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

/// Poucas imagens por vez na TV: abrir dezenas juntas trava a tela.
final _turns = Turns(Device.isTv ? 3 : 12);

/// Fila que deixa no máximo `limit` tarefas rodando ao mesmo tempo.
class Turns {
  Turns(this.limit);

  final int limit;
  final _waiting = Queue<Completer<void>>();
  int _running = 0;

  Future<T> run<T>(Future<T> Function() task) async {
    if (_running >= limit) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future; // quem termina passa a vez, sem soltar a vaga
    } else {
      _running++;
    }
    try {
      return await task();
    } finally {
      if (_waiting.isEmpty) {
        _running--;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }
}

/// FNV-1a de 64 bits: igual em toda abertura (o `hashCode` do Dart não garante).
String stableHash(String text) {
  var h = 0xcbf29ce484222325;
  for (final b in utf8.encode(text)) {
    h = (h ^ b) * 0x100000001b3;
  }
  return (h >>> 32).toRadixString(16).padLeft(8, '0') + (h & 0xffffffff).toRadixString(16).padLeft(8, '0');
}
