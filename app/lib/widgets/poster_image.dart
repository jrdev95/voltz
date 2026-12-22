import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../util/device.dart';
import '../util/disk_image.dart';
import '../util/image_size.dart';
import 'common.dart' show Motion;

/// Capa de cantos redondos, desenhada numa operação só. O caminho
/// comum (fundo, ícone, imagem e recorte antisserrilhado) faz o processador
/// gráfico pintar os mesmos pixels várias vezes, e há dezenas na tela.
class PosterImage extends StatefulWidget {
  const PosterImage({super.key, required this.url, required this.radius});

  final String? url;
  final double radius;

  @override
  State<PosterImage> createState() => _PosterImageState();
}

class _PosterImageState extends State<PosterImage> with SingleTickerProviderStateMixin {
  ImageStream? _stream;
  ImageProvider? _provider;
  // Falhou: sai da memória para poder tentar de novo quando reaparecer.
  late final _listener = ImageStreamListener(_onImage, onError: (_, _) => _provider?.evict());
  ImageInfo? _info;
  Size? _size;

  /// A capa aparece aos poucos (na TV, de uma vez).
  late final _fade = AnimationController(vsync: this, duration: Motion.medium, value: 1);
  bool _resolving = false;

  void _onImage(ImageInfo info, bool _) {
    final first = _info == null;
    _info?.dispose();
    _info = info;
    // Já estava na memória: entra neste mesmo quadro, sem piscar.
    if (_resolving) return;
    if (first && !Device.isTv) _fade.forward(from: 0);
    setState(() {});
  }

  int _height = 0;

  /// Pede a imagem na altura em que aparece. Fora da TV, a capa cresce no voo
  /// até a página do título: só pede de novo quando passa de um degrau.
  void _resolve(Size size) {
    if (size == _size) return;
    final pixels = size.height * MediaQuery.devicePixelRatioOf(context);
    final height = Device.isTv ? pixels.ceil() : decodeSize(pixels);
    if (_size != null && !Device.isTv && height <= _height) return;
    _size = size;
    _height = height;
    _stream?.removeListener(_listener);
    _stream = null;
    final url = widget.url;
    if (url == null || url.isEmpty) return;
    final provider = ResizeImage(DiskImage(url), height: height);
    _provider = provider;
    final stream = _stream = provider.resolve(createLocalImageConfiguration(context));
    _resolving = true;
    stream.addListener(_listener);
    _resolving = false;
  }

  @override
  void didUpdateWidget(PosterImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _size = null;
      _info?.dispose();
      _info = null;
    }
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        _resolve(size);
        return CustomPaint(size: size, painter: _PosterPainter(_info?.image, widget.radius, _fade));
      },
    );
  }
}

class _PosterPainter extends CustomPainter {
  _PosterPainter(this.image, this.radius, this.fade) : super(repaint: fade);

  final ui.Image? image;
  final double radius;
  final Animation<double> fade;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    final img = image;
    // Fundo só enquanto a imagem não cobre tudo.
    if (img == null || fade.value < 1) {
      canvas.drawRRect(shape, Paint()..color = const Color(0xFF262626));
    }
    if (img != null) {
      // Cobre a área toda, centralizada (como BoxFit.cover).
      final sx = size.width / img.width, sy = size.height / img.height;
      final s = sx > sy ? sx : sy;
      final m = Matrix4.translationValues(
        (size.width - img.width * s) / 2,
        (size.height - img.height * s) / 2,
        0,
      )..scaleByDouble(s, s, 1, 1);
      final paint = Paint()
        ..color = Color.fromRGBO(255, 255, 255, fade.value)
        ..shader = ui.ImageShader(
          img,
          TileMode.clamp,
          TileMode.clamp,
          m.storage,
          filterQuality: Device.isTv ? FilterQuality.low : FilterQuality.medium,
        );
      canvas.drawRRect(shape, paint);
    }
  }

  @override
  bool shouldRepaint(_PosterPainter old) => old.image != image || old.radius != radius;
}
