import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../util/device.dart';
import '../util/tv.dart';
import 'common.dart';
import 'pressable.dart';

/// Cores do conteúdo de um [FocusTile] neste momento.
class TileColors {
  const TileColors._(this.focused, this.fg, this.muted);

  /// Em foco no controle da TV.
  final bool focused;
  final Color fg;
  final Color muted;

  static const _rest = TileColors._(false, Colors.white, Color(0x99FFFFFF));
  static const _focus = TileColors._(true, Color(0xFF141414), Color(0xA6141414));
}

/// Item clicável de listas, abas e menus.
///
/// Regra da TV: o item em foco fica branco com texto escuro, e só ele. O que
/// já está escolhido usa um cinza ou um ✓, para nunca confundir os dois.
/// O fundo é pintado aqui, e não pelo `InkWell`: o dele some atrás de qualquer
/// painel com cor própria.
class FocusTile extends StatefulWidget {
  const FocusTile({
    super.key,
    required this.onTap,
    this.onFocus,
    this.repeat = false,
    this.focusNode,
    this.autofocus = false,
    this.selected = false,
    this.color = Colors.transparent,
    this.radius = 12,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    required this.builder,
  });

  final VoidCallback? onTap;

  /// TV: chegou aqui com o controle.
  final VoidCallback? onFocus;

  /// Segurar OK repete a ação (botões de + e −).
  final bool repeat;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool selected;

  /// Fundo em repouso.
  final Color color;
  final double radius;
  final EdgeInsets padding;
  final Widget Function(BuildContext context, TileColors colors) builder;

  @override
  State<FocusTile> createState() => _FocusTileState();
}

class _FocusTileState extends State<FocusTile> {
  bool _on = false;

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (!widget.repeat || e is! KeyRepeatEvent || !isOkKey(e.logicalKey)) return KeyEventResult.ignored;
    widget.onTap?.call();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final focused = _on && Device.isTv;
    final colors = focused ? TileColors._focus : TileColors._rest;
    final Color background = focused
        ? Colors.white
        : widget.selected
        ? Colors.white.withValues(alpha: 0.12)
        : _on
        ? Colors.white.withValues(alpha: 0.08)
        : widget.color;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: Semantics(
        button: true,
        selected: widget.selected,
        child: Pressable(
          behavior: HitTestBehavior.opaque,
          focusNode: widget.focusNode,
          autofocus: widget.autofocus,
          onTap: widget.onTap,
          onHighlight: (v) {
            if (v == _on) return;
            setState(() => _on = v);
            if (v && Device.isTv) widget.onFocus?.call();
          },
          child: AnimatedContainer(
            duration: Motion.fast,
            padding: widget.padding,
            decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(widget.radius)),
            child: IconTheme.merge(
              data: IconThemeData(color: colors.fg),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: colors.fg),
                child: widget.builder(context, colors),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Linha da TV: nome e explicação à esquerda, valor à direita.
class TvRow extends StatelessWidget {
  const TvRow({
    super.key,
    required this.title,
    this.about,
    this.value,
    this.on,
    this.icon,
    this.leading,
    this.onTap,
    this.autofocus = false,
  });

  final String title;
  final String? about;
  final String? value;

  /// Liga/desliga, no lugar do valor.
  final bool? on;
  final IconData? icon;
  final Widget? leading;

  /// Sem ação, a linha ainda recebe foco: é assim que a TV rola a tela.
  final VoidCallback? onTap;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: FocusTile(
        autofocus: autofocus,
        onTap: onTap ?? () {},
        builder: (context, c) => Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 16)],
            if (icon != null) ...[Icon(icon, size: 24), const SizedBox(width: 16)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  if (about != null && about!.isNotEmpty)
                    Text(about!, style: TextStyle(fontSize: 13, height: 1.35, color: c.muted)),
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 24),
              Text(value!, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ],
            if (on != null) ...[
              const SizedBox(width: 24),
              Text(on! ? 'Ligado' : 'Desligado', style: TextStyle(fontSize: 14, color: c.muted)),
              const SizedBox(width: 8),
              Icon(
                on! ? Icons.toggle_on_rounded : Icons.toggle_off_outlined,
                size: 36,
                color: on! ? c.fg : c.muted,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
