import 'package:material_ui/material_ui.dart';

import '../util/app_theme.dart';
import '../util/cover_color.dart';
import '../util/look.dart';
import 'common.dart';
import 'liquid_glass.dart';
import 'look_shapes.dart';

/// Superfície de um cartão no visual em uso. No HyperOS é vidro; [blur] é o vidro
/// líquido de verdade, que curva e desfoca o que passa atrás. É caro: só onde há
/// imagem nítida por baixo.
class LookCard extends StatelessWidget {
  const LookCard({super.key, required this.child, this.radius, this.color, this.blur = false});

  final Widget child;
  final double? radius;
  final Color? color;
  final bool blur;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final r = radius ?? look.cardRadius;
    final glass = look.kind == AppLook.hyper;
    final fill = color ?? look.card;
    if (glass && blur) {
      return LiquidGlass(
        radius: r,
        tint: fill,
        child: CustomPaint(
          // O vidro líquido já desenha a própria luz na borda.
          foregroundPainter: LiquidGlass.ready ? null : GlassEdgePainter(r),
          child: Material(type: MaterialType.transparency, child: child),
        ),
      );
    }
    Widget body = Material(color: fill, child: child);
    if (glass) body = CustomPaint(foregroundPainter: GlassEdgePainter(r), child: body);
    return ClipRRect(borderRadius: BorderRadius.circular(r), child: body);
  }
}

/// Quanto dura a passagem das cores de uma capa para as da outra.
const _colorShift = Duration(milliseconds: 600);

/// As cores de [child] passam aos poucos quando a capa muda. Vai só em volta do
/// que mais aparece: animar o app inteiro redesenharia todas as capas.
class SmoothTheme extends StatelessWidget {
  const SmoothTheme({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final kind = Look.of(context).kind;
    if (!kind.followsCover) return child;
    return AnimatedTheme(
      key: ValueKey(kind),
      data: Theme.of(context),
      duration: _colorShift,
      curve: Curves.easeInOutCubic,
      child: child,
    );
  }
}

/// Faz o visual seguir a capa em [url]: as cores no Material, e as cores e o
/// fundo borrado no HyperOS. Nos outros visuais não muda nada.
class CoverTheme extends StatefulWidget {
  const CoverTheme({super.key, required this.url, this.backdrop = true, required this.child});

  final String? url;

  /// Pinta o fundo atrás de [child]: a cor da capa (Material) ou ela borrada (HyperOS).
  final bool backdrop;
  final Widget child;

  @override
  State<CoverTheme> createState() => _CoverThemeState();
}

class _CoverThemeState extends State<CoverTheme> {
  CoverTint? _tint;
  String? _asked;

  void _ask() {
    final url = widget.url;
    if (!appLook.value.followsCover || url == null || url.isEmpty || url == _asked) return;
    _asked = url;
    final ready = CoverTint.ready(url);
    if (ready != null) {
      _tint = ready;
      return;
    }
    CoverTint.of(url).then((tint) {
      // Uma capa que não abriu não apaga as cores que já estão na tela.
      if (mounted && _asked == url && tint != null) setState(() => _tint = tint);
    });
  }

  @override
  void initState() {
    super.initState();
    appLook.addListener(_onLook);
    _ask();
  }

  @override
  void didUpdateWidget(CoverTheme old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _ask();
  }

  @override
  void dispose() {
    appLook.removeListener(_onLook);
    super.dispose();
  }

  void _onLook() {
    _ask();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final kind = Look.of(context).kind;
    final glass = kind == AppLook.hyper && widget.backdrop;
    final plain = kind == AppLook.material && widget.backdrop;
    var theme = kind.followsCover ? appTheme(kind, _tint?.seed ?? defaultSeed) : Theme.of(context);
    final base = theme.scaffoldBackgroundColor;
    // As telas de dentro deixam o fundo aparecer.
    if (glass || plain) theme = theme.copyWith(scaffoldBackgroundColor: Colors.transparent);
    return Theme(
      data: theme,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (glass) _Backdrop(key: const ValueKey('fundo'), tint: _tint, base: base),
          if (plain)
            AnimatedContainer(
              key: const ValueKey('cor'),
              duration: _colorShift,
              curve: Curves.easeInOutCubic,
              color: base,
            ),
          KeyedSubtree(key: const ValueKey('tela'), child: widget.child),
        ],
      ),
    );
  }
}

class _Backdrop extends StatelessWidget {
  const _Backdrop({super.key, required this.tint, required this.base});

  final CoverTint? tint;
  final Color base;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ColoredBox(
        color: base,
        child: AnimatedSwitcher(
          duration: Motion.slow,
          child: tint == null
              ? const SizedBox.expand()
              : SizedBox.expand(
                  key: ObjectKey(tint),
                  child: RawImage(
                    image: tint!.blurred,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.medium,
                    // Escurece o bastante para o texto branco sobre capas claras.
                    color: base.withValues(alpha: 0.5),
                    colorBlendMode: BlendMode.srcATop,
                  ),
                ),
        ),
      ),
    );
  }
}
