import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../util/look.dart';
import 'dot_icons.dart';
import 'look_surface.dart';
import 'side_nav.dart' show NavItem;

/// O menu de baixo nos visuais Material, HyperOS e Nothing: uma barra solta das
/// bordas, com o conteúdo passando por trás e a marca da aba deslizando.
class LookNav extends StatelessWidget {
  const LookNav({super.key, required this.items, required this.selected, required this.onSelect});

  final List<NavItem> items;
  final int selected;
  final ValueChanged<int> onSelect;

  static const _height = 64.0;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final bar = _SlidingBar(
      key: ValueKey(look.kind),
      items: items,
      selected: selected,
      onSelect: onSelect,
      style: look.kind,
    );
    return DecoratedBox(
      // Escurece o que passa embaixo, para o menu se destacar das capas. No
      // vidro, menos: é o fundo que dá graça a ele.
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            look.background.withValues(alpha: 0),
            look.background.withValues(alpha: look.kind == AppLook.hyper ? 0.35 : 0.85),
          ],
        ),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          // Letra gigante do sistema não cabe ao lado de cinco ícones.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.15,
            child: look.kind == AppLook.hyper
                ? LookCard(radius: _height / 2, color: look.bar, blur: true, child: bar)
                : DecoratedBox(
                    decoration: BoxDecoration(
                      color: look.bar,
                      borderRadius: BorderRadius.circular(_height / 2),
                      boxShadow: const [
                        BoxShadow(color: Color(0x80000000), blurRadius: 20, offset: Offset(0, 6)),
                      ],
                    ),
                    child: Material(type: MaterialType.transparency, child: bar),
                  ),
          ),
        ),
      ),
    );
  }
}

const _dots = [DotIcon.home, DotIcon.addons, DotIcon.trackers, DotIcon.dashboard, DotIcon.settings];

/// Os botões e a marca da aba aberta. As duas pontas da marca têm molas
/// diferentes: a da frente chega antes, e a marca estica no caminho.
class _SlidingBar extends StatefulWidget {
  const _SlidingBar({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelect,
    required this.style,
  });

  final List<NavItem> items;
  final int selected;
  final ValueChanged<int> onSelect;
  final AppLook style;

  @override
  State<_SlidingBar> createState() => _SlidingBarState();
}

class _SlidingBarState extends State<_SlidingBar> with TickerProviderStateMixin {
  late final _front = AnimationController.unbounded(vsync: this, value: 1);
  late final _back = AnimationController.unbounded(vsync: this, value: 1);
  late final _both = Listenable.merge([_front, _back]);

  // De onde a animação atual saiu: largura de cada botão, quanto cada um estava
  // aceso e as pontas da marca. Vazio antes da primeira troca.
  List<double> _fromWidths = const [];
  List<double> _fromLit = const [];
  double _fromLeft = 0;
  double _fromRight = 0;

  // O último desenho, para uma troca no meio da outra continuar dali.
  List<double> _widths = const [];
  List<double> _lit = const [];
  double _left = 0;
  double _right = 0;

  /// Quanto a marca está atrás de cada ícone agora: é isso que muda a cor dele.
  List<double> _covered = const [];

  double _coverage(double center) => (math.min(center - _left, _right - center) / 14 + 0.3).clamp(0.0, 1.0);

  bool get _material => widget.style == AppLook.material;

  /// Material: viva, com um pulinho no fim. HyperOS: macia, sem passar do ponto.
  (SpringDescription, SpringDescription) get _springs {
    SpringDescription spring(double stiffness, double ratio) =>
        SpringDescription.withDampingRatio(mass: 1, stiffness: stiffness, ratio: ratio);
    return switch (widget.style) {
      AppLook.material => (spring(420, 0.62), spring(190, 0.72)),
      AppLook.hyper => (spring(190, 0.95), spring(95, 1)),
      _ => (spring(500, 0.9), spring(260, 1)),
    };
  }

  @override
  void didUpdateWidget(_SlidingBar old) {
    super.didUpdateWidget(old);
    if (old.selected == widget.selected || _widths.isEmpty) return;
    _fromWidths = _widths;
    _fromLit = _lit;
    _fromLeft = _left;
    _fromRight = _right;
    if (MediaQuery.disableAnimationsOf(context)) {
      _front.value = 1;
      _back.value = 1;
      return;
    }
    final (front, back) = _springs;
    // O fim da mola é cravado em 1: senão ela para um fio antes.
    _front.animateWith(SpringSimulation(front, 0, 1, 0, snapToEnd: true));
    _back.animateWith(SpringSimulation(back, 0, 1, 0, snapToEnd: true));
  }

  @override
  void dispose() {
    _front.dispose();
    _back.dispose();
    super.dispose();
  }

  /// Largura de cada botão quando a aba [open] está parada. No Material, a
  /// aberta cresce para caber o nome.
  List<double> _rest(BuildContext context, double width, int open) {
    final n = widget.items.length;
    if (!_material) return List.filled(n, width / n);
    final text = TextPainter(
      text: TextSpan(
        text: widget.items[open].label,
        style: DefaultTextStyle.of(context).style.merge(_labelStyle),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final big = math.min(text.width + 24 + 8 + 38, width - 40.0 * (n - 1));
    text.dispose();
    return [for (var i = 0; i < n; i++) i == open ? big : (width - big) / (n - 1)];
  }

  static const _labelStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w700);

  static double _mix(double a, double b, double t) => a + (b - a) * t;

  @override
  Widget build(BuildContext context) {
    const pad = 6.0;
    return SizedBox(
      height: LookNav._height,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth - pad * 2;
          final target = _rest(context, width, widget.selected);
          final toLeft = target.take(widget.selected).fold(0.0, (a, b) => a + b);
          final toRight = toLeft + target[widget.selected];
          return AnimatedBuilder(
            animation: _both,
            builder: (context, _) {
              final f = _front.value, b = _back.value;
              final from = _fromWidths.length == target.length;
              _widths = [
                for (var i = 0; i < target.length; i++)
                  from ? math.max(0, _mix(_fromWidths[i], target[i], f)) : target[i],
              ];
              _lit = [
                for (var i = 0; i < target.length; i++)
                  _mix(from ? _fromLit[i] : 0, i == widget.selected ? 1 : 0, from ? f : 1).clamp(0.0, 1.0),
              ];
              final right = !from || toLeft >= _fromLeft;
              _left = from ? _mix(_fromLeft, toLeft, right ? b : f) : toLeft;
              _right = from ? _mix(_fromRight, toRight, right ? f : b) : toRight;
              // O pulinho da mola não pode levar a marca para fora da barra.
              _left = _left.clamp(0.0, width - 20);
              _right = _right.clamp(_left + 20, width);
              var start = 0.0;
              _covered = [for (final w in _widths) _coverage((start += w) - w / 2)];
              return CustomPaint(
                painter: _MarkPainter(
                  style: widget.style,
                  left: pad + _left,
                  right: pad + _right,
                  // Quanto falta para a marca assentar: ela afina enquanto corre.
                  motion: from ? math.min(1, (f - b).abs() * 2.2) : 0,
                  settle: from ? b.clamp(0.0, 1.0) : 1,
                  color: _material ? Look.of(context).play : Colors.white,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: pad),
                  child: Row(
                    children: [
                      for (var i = 0; i < target.length; i++)
                        SizedBox(width: _fitted(i, width), child: _button(context, i, from ? f : 1)),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  /// A mola passa um pouco do ponto; a soma das larguras não pode.
  double _fitted(int i, double width) {
    final sum = _widths.fold(0.0, (a, b) => a + b);
    return sum > width ? _widths[i] * width / sum : _widths[i];
  }

  Widget _button(BuildContext context, int i, double progress) => Semantics(
    button: true,
    selected: i == widget.selected,
    label: widget.items[i].label,
    excludeSemantics: true,
    onTap: () => widget.onSelect(i),
    child: InkWell(
      customBorder: const StadiumBorder(),
      // A resposta ao toque é a própria marca: a mancha do Android sobrava em volta dela.
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      onTap: () => widget.onSelect(i),
      child: SizedBox.expand(child: Center(child: _face(context, i, progress))),
    ),
  );

  Widget _face(BuildContext context, int i, double progress) {
    final look = Look.of(context);
    final item = widget.items[i];
    final lit = _lit[i];
    final covered = _covered[i];
    final chosen = i == widget.selected;
    // Um pulso que começa e acaba em zero, só na aba que acabou de abrir.
    final pulse = chosen ? progress.clamp(0.0, 1.0) : 0.0;
    final bump = math.sin(math.pi * pulse);
    switch (widget.style) {
      case AppLook.material:
        final color = Color.lerp(look.muted, look.onPlay, covered)!;
        final icon = Transform.rotate(
          angle: -0.22 * bump,
          child: Transform.scale(
            scale: 1 + 0.28 * bump,
            child: Icon(lit > 0.5 ? item.selectedIcon : item.icon, size: 24, color: color),
          ),
        );
        if (lit < 0.02) return icon;
        return ClipRect(
          child: OverflowBox(
            maxWidth: double.infinity,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                icon,
                ClipRect(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    widthFactor: lit,
                    child: Opacity(
                      opacity: ((lit - 0.35) / 0.65).clamp(0.0, 1.0),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(item.label, maxLines: 1, style: _labelStyle.copyWith(color: color)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      case AppLook.hyper:
        return Transform.scale(
          scale: 1 + 0.06 * lit + 0.10 * bump,
          child: Icon(
            lit > 0.5 ? item.selectedIcon : item.icon,
            size: 25,
            color: Colors.white.withValues(alpha: 0.78 + 0.22 * lit),
          ),
        );
      default:
        return CustomPaint(
          size: const Size.square(24),
          painter: DotIconPainter(
            _dots[i],
            color: Color.lerp(const Color(0xFFBDBDBD), Colors.black, covered)!,
            pulse: pulse,
          ),
        );
    }
  }
}

/// A marca da aba aberta.
class _MarkPainter extends CustomPainter {
  const _MarkPainter({
    required this.style,
    required this.left,
    required this.right,
    required this.motion,
    required this.settle,
    required this.color,
  });

  final AppLook style;
  final double left;
  final double right;
  final double motion;
  final double settle;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final material = style == AppLook.material;
    final thin = motion * (material ? 9 : 5);
    final rect = Rect.fromLTRB(left, 6 + thin, right, size.height - 6 - thin);
    // Material: sai como quadrado de canto macio e vira cápsula ao assentar.
    final round = rect.height / 2;
    final corner = material ? round * (0.5 + 0.5 * settle) : round;
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(corner));
    if (style != AppLook.hyper) {
      canvas.drawRRect(shape, Paint()..color = color);
      return;
    }
    // HyperOS: uma gota de vidro mais clara dentro do vidro.
    canvas.drawRRect(
      shape,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x52FFFFFF), Color(0x24FFFFFF), Color(0x38FFFFFF)],
          stops: [0, 0.55, 1],
        ).createShader(rect),
    );
    canvas.drawRRect(
      shape.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xB3FFFFFF), Color(0x1FFFFFFF), Color(0x66FFFFFF)],
          stops: [0, 0.5, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.left != left ||
      old.right != right ||
      old.motion != motion ||
      old.settle != settle ||
      old.color != color ||
      old.style != style;
}
