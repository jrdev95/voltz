import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Vidro líquido do visual HyperOS: a borda curva o que passa atrás, como uma
/// lente. Onde a placa de vídeo não aceita (sem Impeller), vira só desfoque.
class LiquidGlass extends StatelessWidget {
  const LiquidGlass({
    super.key,
    required this.radius,
    required this.tint,
    this.blur = 5,
    required this.child,
  });

  final double radius;

  /// A cor do vidro; a opacidade diz quanto ela cobre o fundo.
  final Color tint;

  /// Desfoque do miolo.
  final double blur;
  final Widget child;

  static ui.FragmentProgram? _program;

  /// O vidro está valendo (e não o desfoque comum).
  static bool get ready => _program != null;

  /// Chamar antes da interface, no celular.
  static Future<void> load() async {
    if (!ui.ImageFilter.isShaderFilterSupported) return;
    try {
      _program = await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
    } catch (_) {
      // Fica o desfoque comum.
    }
  }

  @override
  Widget build(BuildContext context) {
    final program = _program;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: program == null
          ? BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: ColoredBox(color: tint, child: child),
            )
          : _Refraction(
              program: program,
              radius: radius,
              tint: tint,
              blur: blur,
              pixels: MediaQuery.devicePixelRatioOf(context),
              // Rolando, o vidro muda de lugar na tela sem ser redesenhado.
              scroll: Scrollable.maybeOf(context)?.position,
              child: child,
            ),
    );
  }
}

class _Refraction extends SingleChildRenderObjectWidget {
  const _Refraction({
    required this.program,
    required this.radius,
    required this.tint,
    required this.blur,
    required this.pixels,
    required this.scroll,
    required super.child,
  });

  final ui.FragmentProgram program;
  final double radius;
  final Color tint;
  final double blur;
  final double pixels;
  final Listenable? scroll;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderRefraction(program.fragmentShader())
    ..screen = View.of(context).physicalSize
    ..update(this);

  @override
  void updateRenderObject(BuildContext context, _RenderRefraction object) => object
    ..screen = View.of(context).physicalSize
    ..update(this);
}

class _RenderRefraction extends RenderProxyBox {
  _RenderRefraction(this._shader);

  final ui.FragmentShader _shader;
  late double _radius;
  late Color _tint;
  late double _blur;
  late double _pixels;
  Size screen = Size.zero;
  Listenable? _scroll;

  void update(_Refraction w) {
    _radius = w.radius;
    _tint = w.tint;
    _blur = w.blur;
    _pixels = w.pixels;
    if (_scroll != w.scroll) {
      if (attached) _scroll?.removeListener(markNeedsPaint);
      _scroll = w.scroll;
      if (attached) _scroll?.addListener(markNeedsPaint);
    }
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _scroll?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _scroll?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _shader.dispose();
    super.dispose();
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null || size.isEmpty) {
      layer = null;
      return;
    }
    final origin = localToGlobal(Offset.zero) * _pixels;
    // Os dois primeiros (tamanho da imagem de trás) são do Flutter.
    final values = [
      screen.width,
      screen.height,
      origin.dx,
      origin.dy,
      size.width * _pixels,
      size.height * _pixels,
      _radius * _pixels,
      _pixels,
      _blur,
      _tint.r,
      _tint.g,
      _tint.b,
      _tint.a,
    ];
    for (final (i, v) in values.indexed) {
      _shader.setFloat(i + 2, v);
    }
    final glass = (layer as BackdropFilterLayer?) ?? BackdropFilterLayer();
    glass.filter = ui.ImageFilter.shader(_shader, filterQuality: FilterQuality.low);
    layer = glass;
    context.pushLayer(glass, super.paint, offset);
  }
}
