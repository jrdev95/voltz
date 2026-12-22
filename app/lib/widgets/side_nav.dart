import 'package:material_ui/material_ui.dart';

import '../util/device.dart';
import '../util/tv.dart';
import 'common.dart';
import 'pressable.dart';

class NavItem {
  const NavItem(this.icon, this.selectedIcon, this.label);
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

const accent = Color(0xFF8B6CFF);
const accentBlue = Color(0xFF4F8CFF);

/// Barra lateral fina e transparente, por cima do conteúdo (na tela inicial o
/// destaque passa por trás). Só ícones; o nome aparece ao lado ao passar o
/// mouse. A aba ativa fica com o ícone aceso e uma marca fina à esquerda.
class SideNav extends StatelessWidget {
  const SideNav({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelect,
    this.trackerCount,
    this.trackersIndex,
  });

  final List<NavItem> items;
  final int selected;
  final ValueChanged<int> onSelect;

  /// Trackers ativos (do core). `null` enquanto carrega.
  final int? trackerCount;

  /// Aba aberta ao clicar no contador de trackers.
  final int? trackersIndex;

  static const width = 88.0;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    // Telas baixas (TV, celular deitado): menos espaço entre os itens e, se
    // ainda não couber, sem logo e sem o contador.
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
          if (h >= 480) ...[const SizedBox(height: 26), const _Logo()],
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
          if (trackersIndex != null && h >= 620) ...[
            _TrackerCount(count: trackerCount, onTap: () => onSelect(trackersIndex!)),
            const SizedBox(height: 26),
          ],
        ],
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Voltz',
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: const LinearGradient(
            colors: [accent, accentBlue],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(color: accent.withValues(alpha: 0.3), blurRadius: 12, offset: const Offset(0, 3)),
          ],
        ),
        child: const Icon(Icons.bolt_rounded, color: Colors.white, size: 21),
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
                    boxShadow: softShadow([BoxShadow(color: accent.withValues(alpha: 0.8), blurRadius: 10)]),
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
                    shadows: selected && !Device.isTv
                        ? [Shadow(color: accent.withValues(alpha: 0.9), blurRadius: 14)]
                        : null,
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
                          color: const Color(0xF21E1F28),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                          boxShadow: softShadow(const [BoxShadow(color: Colors.black54, blurRadius: 12)]),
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

/// Trackers ativos no pé da barra: ponto verde "ao vivo" e o número.
class _TrackerCount extends StatelessWidget {
  const _TrackerCount({required this.count, required this.onTap});

  final int? count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = count;
    final live = c != null && c > 0;
    const green = Color(0xFF3DDC84);
    return Tooltip(
      message: c == null ? 'Carregando trackers…' : '$c trackers ativos',
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Column(
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: live ? green : Colors.white24,
                      boxShadow: live
                          ? [BoxShadow(color: green.withValues(alpha: 0.7), blurRadius: 6)]
                          : null,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    c?.toString() ?? '…',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Colors.white70),
                  ),
                ],
              ),
              const Text('trackers', style: TextStyle(fontSize: 10, color: Colors.white38)),
            ],
          ),
        ),
      ),
    );
  }
}
