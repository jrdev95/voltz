import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/services.dart' show HardwareKeyboard, KeyDownEvent, KeyEvent;
import 'package:material_ui/material_ui.dart';

import 'side_nav.dart' show accent;
import 'voltz_mark.dart';

/// Abertura do app: o V é traçado, o raio o corta num clarão, o nome aparece e a
/// tela se abre. O app já carrega por baixo, então isto não atrasa nada.
/// Clique, toque ou qualquer tecla pula.
class Intro extends StatefulWidget {
  const Intro({super.key, required this.child});

  final Widget child;

  @override
  State<Intro> createState() => _IntroState();
}

class _IntroState extends State<Intro> with TickerProviderStateMixin {
  static const _name = 'Voltz Cine';

  late final _show = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  late final _leave = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
  late final _open = CurvedAnimation(parent: _leave, curve: Curves.easeInOutCubic);
  late final _appScale = Tween(begin: 1.04, end: 1.0).animate(_open);
  Timer? _start;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _show.addStatusListener((s) {
      if (s == AnimationStatus.completed) _leave.forward();
    });
    _leave.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) setState(_finish);
    });
    HardwareKeyboard.instance.addHandler(_onKey);
    // Começa depois do primeiro quadro: é quando a janela aparece (maximizada).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        // O sistema pede menos movimento: vai direto para o app.
        _leave.value = 1;
        return;
      }
      _start = Timer(const Duration(milliseconds: 200), _show.forward);
    });
  }

  void _finish() {
    _done = true;
    HardwareKeyboard.instance.removeHandler(_onKey);
  }

  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent) _skip();
    return true; // a tecla que pula a abertura não deve acionar nada por baixo
  }

  void _skip() {
    _start?.cancel();
    _show.stop();
    if (!_leave.isAnimating) _leave.forward();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _start?.cancel();
    _open.dispose();
    _show.dispose();
    _leave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ScaleTransition(scale: _appScale, child: widget.child),
        if (!_done)
          ExcludeSemantics(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (_) => _skip(),
              child: FadeTransition(
                opacity: ReverseAnimation(_open),
                // Material: sem ele o texto sairia com o estilo de erro do Flutter.
                child: Material(
                  color: const Color(0xFF141414),
                  child: ScaleTransition(
                    scale: Tween(begin: 1.0, end: 1.25).animate(_open),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // O clarão passa dos limites da caixa: não há recorte aqui.
                        CustomPaint(size: const Size.square(132), painter: _MarkPainter(_show)),
                        const SizedBox(height: 28),
                        AnimatedBuilder(animation: _show, builder: (context, _) => _wordmark()),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _wordmark() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < _name.length; i++)
          Builder(
            builder: (context) {
              final t = _part(_show.value, 0.42 + i * 0.024, 0.66 + i * 0.024, Curves.easeOutCubic);
              return Opacity(
                opacity: t,
                child: Transform.translate(
                  offset: Offset(0, 18 * (1 - t)),
                  child: Text(
                    _name[i],
                    style: TextStyle(
                      fontSize: 46,
                      fontWeight: i < 5 ? FontWeight.w800 : FontWeight.w400,
                      letterSpacing: 0.5,
                      height: 1.1,
                      color: i < 5 ? Colors.white : accent,
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

/// Trecho [begin, end] da animação, de 0 a 1.
double _part(double t, double begin, double end, [Curve curve = Curves.linear]) =>
    curve.transform(((t - begin) / (end - begin)).clamp(0.0, 1.0));

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.animation) : super(repaint: animation);

  final Animation<double> animation;

  static final PathMetric _outline = VoltzShape.whole.computeMetrics().first;
  static const Rect _tile = Rect.fromLTWH(4, 4, 100, 100);

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    final trace = _part(t, 0, 0.3, Curves.easeInOutCubic);
    final ignite = _part(t, 0.28, 0.5, Curves.easeOutBack);
    final fill = _part(t, 0.28, 0.36);
    // Clarão: acende rápido e assenta num brilho suave.
    final flash = _part(t, 0.27, 0.33) * (1 - 0.72 * _part(t, 0.33, 0.7, Curves.easeOut));
    final wave = _part(t, 0.3, 0.75, Curves.easeOutCubic);

    canvas.save();
    canvas.scale(size.width / 108);
    const center = Offset(54, 54);

    if (flash > 0) {
      const radius = 190.0;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              accent.withValues(alpha: 0.35 * flash),
              accent.withValues(alpha: 0.08 * flash),
              accent.withValues(alpha: 0),
            ],
            stops: const [0, 0.45, 1],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
    if (wave > 0 && wave < 1) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(_tile.inflate(90 * wave), Radius.circular(24 + 90 * wave)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * (1 - wave)
          ..color = Colors.white.withValues(alpha: 0.5 * (1 - wave)),
      );
    }

    // O quadrado do ícone cresce atrás do símbolo quando ele acende.
    if (fill > 0) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.scale(math.max(0, 0.7 + 0.3 * ignite));
      canvas.translate(-center.dx, -center.dy);
      canvas.drawRRect(
        RRect.fromRectAndRadius(_tile, const Radius.circular(24)),
        Paint()..color = const Color(0xFF1A1C19).withValues(alpha: fill),
      );
      canvas.restore();
      canvas.drawPath(VoltzShape.mark, Paint()..color = accent.withValues(alpha: fill));
    }

    // Traço do V: brilho largo por baixo, linha fina por cima. Some quando
    // ele acende, para o raio aparecer vazado.
    if (trace > 0 && fill < 1) {
      final path = _outline.extractPath(0, _outline.length * trace);
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(
        path,
        line
          ..strokeWidth = 9
          ..color = accent.withValues(alpha: 0.35 * (1 - fill)),
      );
      canvas.drawPath(
        path,
        line
          ..strokeWidth = 3
          ..color = accent.withValues(alpha: 1 - fill),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.animation != animation;
}
