import 'package:material_ui/material_ui.dart';

import '../util/device.dart';
import 'common.dart';
import 'pressable.dart';
import 'voltz_mark.dart';

class NavItem {
  const NavItem(this.icon, this.selectedIcon, this.label);
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// O amarelo do símbolo. Só no logo e no que marca progresso ou escolha: o resto
/// da interface é neutro, para as capas serem a cor da tela.
const accent = Color(0xFFFFDB6B);

/// Barra lateral da TV e do celular deitado: fina e transparente, por cima do conteúdo (na tela inicial o
/// destaque passa por trás). Só ícones; o nome aparece ao lado ao passar o
/// mouse. A aba ativa fica com o ícone aceso e uma marca fina à esquerda.
class SideNav extends StatelessWidget {
  const SideNav({super.key, required this.items, required this.selected, required this.onSelect});

  final List<NavItem> items;
  final int selected;
  final ValueChanged<int> onSelect;

  static const width = 88.0;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    // Telas baixas (TV, celular deitado): menos espaço entre os itens e, se
    // ainda não couber, sem o logo.
    final h = MediaQuery.sizeOf(context).height;
    final gap = h < 620 ? (h < 480 ? 2.0 : 5.0) : 10.0;
    return Container(
      width: width,
      // Só um véu escuro, para os ícones aparecerem sobre imagens claras.
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [bg.withValues(alpha: 0.75), bg.withValues(alpha: 0)]),
      ),
      child: Column(
        children: [
          if (h >= 480) ...[const SizedBox(height: 26), const VoltzMark(size: 34)],
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < items.length; i++)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: gap),
                      child: _RailItem(item: items[i], selected: i == selected, onTap: () => onSelect(i)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RailItem extends StatefulWidget {
  const _RailItem({required this.item, required this.selected, required this.onTap});

  final NavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final lit = selected || _hover;
    return Semantics(
      button: true,
      selected: selected,
      label: widget.item.label,
      child: Pressable(
        onHighlight: (v) => setState(() => _hover = v),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: SizedBox(
          width: SideNav.width,
          height: 52,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              // Marca da aba ativa, colada na borda esquerda.
              Positioned(
                left: 0,
                child: AnimatedContainer(
                  duration: Motion.medium,
                  curve: Motion.curve,
                  width: 3,
                  height: selected ? 26 : 0,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: const BorderRadius.horizontal(right: Radius.circular(3)),
                  ),
                ),
              ),
              AnimatedContainer(
                duration: Motion.fast,
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(
                    alpha: _hover ? (Device.isTv ? 0.22 : (selected ? 0 : 0.08)) : 0,
                  ),
                ),
                child: AnimatedScale(
                  scale: lit ? 1.08 : 1,
                  duration: Motion.fast,
                  child: Icon(
                    selected ? widget.item.selectedIcon : widget.item.icon,
                    size: 27,
                    color: selected ? Colors.white : (_hover ? Colors.white : Colors.white54),
                  ),
                ),
              ),
              // Nome ao lado, só no hover.
              Positioned(
                left: SideNav.width - 6,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _hover ? 1 : 0,
                    duration: Motion.fast,
                    child: AnimatedSlide(
                      offset: _hover ? Offset.zero : const Offset(-0.15, 0),
                      duration: Motion.fast,
                      curve: Motion.curve,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: const Color(0xF22A2A2A),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                        ),
                        child: Text(
                          widget.item.label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
