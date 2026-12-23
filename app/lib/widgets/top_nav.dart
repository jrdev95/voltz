import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'pressable.dart';
import 'side_nav.dart' show NavItem, accent;
import 'voltz_mark.dart';
import 'voltz_word.dart';

/// Menu do computador, igual ao da TV: a marca à esquerda, a busca no centro
/// da janela e as áreas em ícones à direita. Transparente sobre o destaque da
/// tela inicial.
class TopNav extends StatelessWidget {
  const TopNav({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelect,
    required this.solid,
    required this.search,
  });

  /// Cada área, pelo número da aba.
  final Map<int, NavItem> items;
  final int selected;
  final ValueChanged<int> onSelect;

  /// Há conteúdo rolando por baixo: precisa de fundo.
  final ValueListenable<bool> solid;

  /// Recebe se a barra está sobre uma imagem.
  final Widget Function(bool overImage) search;

  static const height = 64.0;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    // Tablet: a barra de status fica por cima do app.
    final top = MediaQuery.paddingOf(context).top;
    final width = MediaQuery.sizeOf(context).width;
    // Os dois lados têm a mesma largura: a busca fica no centro da janela.
    final searchWidth = math.min(440.0, math.max(160.0, width - 500));
    return ValueListenableBuilder(
      valueListenable: solid,
      builder: (context, on, _) => AnimatedContainer(
        duration: Motion.medium,
        height: height + top,
        color: bg.withValues(alpha: on ? 1 : 0),
        padding: EdgeInsets.fromLTRB(48, top, 48, 0),
        child: Row(
          children: [
            Expanded(
              child: Row(
                spacing: 12,
                children: [const VoltzMark(size: 28), if (width >= 820) const VoltzWordmark(width: 112)],
              ),
            ),
            SizedBox(
              width: searchWidth,
              child: Stack(
                children: [
                  // Desfoque leve do que está atrás. Rolando, a barra já tem
                  // fundo: sem ele, a placa de vídeo trabalha menos.
                  Positioned.fill(
                    child: on
                        ? const SizedBox()
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                              child: const SizedBox.expand(),
                            ),
                          ),
                  ),
                  search(!on),
                ],
              ),
            ),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 4,
                children: [
                  for (final MapEntry(:key, :value) in items.entries)
                    _NavIcon(item: value, selected: key == selected, onTap: () => onSelect(key)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Só o ícone; o nome aparece ao lado com o mouse em cima.
class _NavIcon extends StatefulWidget {
  const _NavIcon({required this.item, required this.selected, required this.onTap});

  final NavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_NavIcon> createState() => _NavIconState();
}

class _NavIconState extends State<_NavIcon> {
  bool _hover = false;

  static const _dark = Color(0xFF141414);

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return Semantics(
      button: true,
      selected: widget.selected,
      label: item.label,
      child: Pressable(
        behavior: HitTestBehavior.opaque,
        onHighlight: (v) => setState(() => _hover = v),
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: Motion.fast,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: _hover ? 1 : 0),
            borderRadius: BorderRadius.circular(8),
          ),
          child: AnimatedSize(
            duration: Motion.fast,
            curve: Motion.curve,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Aba aberta: ícone cheio, no amarelo do símbolo.
                Icon(
                  widget.selected ? item.selectedIcon : item.icon,
                  size: 22,
                  color: _hover
                      ? _dark
                      : widget.selected
                      ? accent
                      : Colors.white70,
                ),
                if (_hover)
                  Padding(
                    padding: const EdgeInsets.only(left: 8, right: 4),
                    child: ExcludeSemantics(
                      child: Text(
                        item.label,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _dark),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
