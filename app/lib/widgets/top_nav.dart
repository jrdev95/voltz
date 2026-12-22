import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'pressable.dart';
import 'voltz_mark.dart';

/// Menu do computador: as áreas à esquerda, a busca no centro da janela e os
/// atalhos à direita. Transparente sobre o destaque da tela inicial.
class TopNav extends StatelessWidget {
  const TopNav({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelect,
    required this.solid,
    required this.search,
    required this.actions,
  });

  /// Nome de cada área, pelo número da aba.
  final Map<int, String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  /// Há conteúdo rolando por baixo: precisa de fundo.
  final ValueListenable<bool> solid;
  final Widget search;
  final List<Widget> actions;

  static const height = 64.0;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    // Os dois lados têm a mesma largura: a busca fica no centro da janela.
    final searchWidth = math.min(440.0, math.max(160.0, MediaQuery.sizeOf(context).width - 500));
    return ValueListenableBuilder(
      valueListenable: solid,
      builder: (context, on, child) => AnimatedContainer(
        duration: Motion.medium,
        height: height,
        color: bg.withValues(alpha: on ? 1 : 0),
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: child,
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                const SizedBox(width: 20),
                const VoltzMark(size: 26),
                const SizedBox(width: 16),
                for (final MapEntry(:key, :value) in labels.entries)
                  _NavLabel(label: value, selected: key == selected, onTap: () => onSelect(key)),
              ],
            ),
          ),
          SizedBox(width: searchWidth, child: search),
          Expanded(
            child: Row(mainAxisAlignment: MainAxisAlignment.end, spacing: 4, children: actions),
          ),
        ],
      ),
    );
  }
}

class _NavLabel extends StatefulWidget {
  const _NavLabel({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_NavLabel> createState() => _NavLabelState();
}

class _NavLabelState extends State<_NavLabel> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: widget.selected,
      child: Pressable(
        behavior: HitTestBehavior.opaque,
        onHighlight: (v) => setState(() => _hover = v),
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Text(
            widget.label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: widget.selected ? FontWeight.w700 : FontWeight.w500,
              color: widget.selected || _hover ? Colors.white : Colors.white70,
            ),
          ),
        ),
      ),
    );
  }
}

/// Atalho da direita do menu.
class TopNavAction extends StatelessWidget {
  const TopNavAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: 22,
      style: IconButton.styleFrom(
        foregroundColor: selected ? Colors.white : Colors.white70,
        backgroundColor: selected ? Colors.white.withValues(alpha: 0.12) : null,
      ),
      icon: Icon(icon),
    );
  }
}
