import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'focus_tile.dart';
import 'panel.dart';
import 'side_nav.dart' show NavItem, accent;
import 'voltz_mark.dart';
import 'voltz_word.dart';

/// As seções de Ajustes: ao descer do menu, o foco entra por elas.
final tvSections = GlobalKey<TvMenuState>();

/// Lista de abas ou seções da TV. Voltar para ela cai sempre no item escolhido, e não
/// no que estiver mais perto na tela.
class TvMenu extends StatefulWidget {
  const TvMenu({
    super.key,
    this.axis = Axis.vertical,
    this.firstApart = false,
    required this.count,
    required this.selected,
    required this.builder,
    this.onFocused,
  });

  final Axis axis;

  /// O primeiro de um lado e os outros no outro extremo.
  final bool firstApart;
  final int count;
  final int selected;

  /// Recebe o foco e o aviso de cada item, para o [FocusTile] dele.
  final Widget Function(BuildContext context, int index, FocusNode node, VoidCallback onFocus) builder;
  final ValueChanged<int>? onFocused;

  @override
  State<TvMenu> createState() => TvMenuState();
}

class TvMenuState extends State<TvMenu> {
  late final _nodes = List.generate(widget.count, (i) => FocusNode(debugLabel: 'menu $i'));
  bool _inside = false;

  /// Vai para o item ao lado, sem dar a volta nas pontas.
  void move(int step) {
    final now = _nodes.indexWhere((n) => n.hasFocus);
    if (now >= 0) _nodes[(now + step).clamp(0, widget.count - 1)].requestFocus();
  }

  FocusNode nodeAt(int i) => _nodes[i];

  FocusNode get selectedNode => _nodes[widget.selected.clamp(0, widget.count - 1)];

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    super.dispose();
  }

  void _onItem(int i) {
    if (!_inside) {
      _inside = true;
      if (i != widget.selected) return selectedNode.requestFocus();
    }
    if (i != widget.selected) widget.onFocused?.call(i);
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (v) {
        if (!v) _inside = false;
      },
      child: Flex(
        direction: widget.axis,
        mainAxisSize: widget.firstApart ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: widget.axis == Axis.vertical
            ? CrossAxisAlignment.stretch
            : CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < widget.count; i++) ...[
            widget.builder(context, i, _nodes[i], () => _onItem(i)),
            if (i == 0 && widget.firstApart) const Spacer(),
          ],
        ],
      ),
    );
  }
}

/// Menu da TV, em cima: seta para cima chega nele, para baixo volta ao conteúdo.
/// A busca fica no centro; passar por ela só a destaca, e o OK abre o teclado.
/// Some ao rolar o Início, e reaparece no topo ou quando recebe o foco.
class TvNav extends StatefulWidget {
  const TvNav({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelect,
    required this.hidden,
    required this.search,
    required this.onTyping,
    required this.onSubmit,
    this.onLeave,
  });

  /// As abas, da esquerda para a direita. A busca vem antes delas.
  final List<NavItem> items;
  final int selected;
  final ValueChanged<int> onSelect;
  final bool hidden;
  final TextEditingController search;
  final ValueChanged<String> onTyping;
  final ValueChanged<String> onSubmit;

  /// A tela aberta pode dizer onde o foco entra (devolve `true`).
  final bool Function()? onLeave;

  static const height = 76.0;
  static const _searchWidth = 300.0;

  /// Margem lateral das telas da TV: muitas cortam um pouco as bordas.
  static const inset = 48.0;

  @override
  State<TvNav> createState() => TvNavState();
}

class TvNavState extends State<TvNav> {
  final _menu = GlobalKey<TvMenuState>();
  bool _focused = false;
  bool _editing = false; // teclado na busca
  late final _field = FocusNode()..addListener(_onField);
  bool _called = false; // o Voltar pediu o menu: aparece antes de receber o foco

  bool get focused => _focused;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _onField() {
    if (!_field.hasFocus && _editing) setState(() => _editing = false);
  }

  void _edit() {
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _field.requestFocus();
    });
  }

  /// Fecha o teclado e deixa o foco na barra. `false` se não estava digitando.
  bool stopEditing() {
    if (!_editing) return false;
    _menu.currentState?.nodeAt(0).requestFocus();
    return true;
  }

  void focus() {
    setState(() => _called = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _menu.currentState?.selectedNode.requestFocus();
    });
  }

  /// Desce do menu para o conteúdo.
  void leave() {
    if (!_focused || (widget.onLeave?.call() ?? false)) return;
    FocusManager.instance.primaryFocus?.focusInDirection(TraversalDirection.down);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowDown) {
      if (e is KeyDownEvent) leave();
      return KeyEventResult.handled;
    }
    // Nas pontas, a seta para o lado cairia numa capa lá embaixo.
    final step = k == LogicalKeyboardKey.arrowLeft
        ? -1
        : k == LogicalKeyboardKey.arrowRight
        ? 1
        : 0;
    // Digitando, as setas para o lado movem o cursor.
    if (step == 0 || _editing) return KeyEventResult.ignored;
    _menu.currentState?.move(step);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final hidden = widget.hidden && !_focused && !_called;
    return ExcludeFocus(
      excluding: hidden,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        onFocusChange: (v) => setState(() {
          _focused = v;
          if (!v) _called = false;
        }),
        child: AnimatedSlide(
          offset: Offset(0, hidden ? -1 : 0),
          duration: Motion.medium,
          curve: Motion.curve,
          child: Container(
            height: TvNav.height,
            padding: const EdgeInsets.symmetric(horizontal: TvNav.inset),
            // Escurece só o topo da imagem, para os nomes se lerem.
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [bg.withValues(alpha: 0.9), bg.withValues(alpha: 0.6), bg.withValues(alpha: 0)],
                stops: const [0, 0.55, 1],
              ),
            ),
            child: Row(
              children: [
                // O que falta para a busca cair no meio da tela.
                SizedBox(
                  width: (MediaQuery.sizeOf(context).width - TvNav._searchWidth) / 2 - TvNav.inset,
                  child: const Row(spacing: 12, children: [VoltzMark(size: 32), VoltzWordmark(width: 124)]),
                ),
                Expanded(
                  child: TvMenu(
                    firstApart: true,
                    key: _menu,
                    axis: Axis.horizontal,
                    count: widget.items.length + 1,
                    selected: widget.selected + 1,
                    builder: (context, i, node, onFocus) =>
                        i == 0 ? _searchBar(node, onFocus, hidden) : _item(i - 1, node, onFocus),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _searchBar(FocusNode node, VoidCallback onFocus, bool hidden) {
    return SizedBox(
      width: TvNav._searchWidth,
      height: 44,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Desfoque leve do banner atrás da barra. Só ali e só com ela à
          // mostra: é uma área pequena, então pesa pouco.
          if (widget.selected == 0 && !hidden)
            ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: const SizedBox.expand(),
              ),
            ),
          // Fica por baixo do campo: ao terminar de digitar, o foco volta aqui.
          ListenableBuilder(
            listenable: widget.search,
            builder: (context, _) => FocusTile(
              focusNode: node,
              onFocus: onFocus,
              onTap: _edit,
              // Mais clara que o fundo e translúcida, para o desfoque aparecer.
              color: widget.selected == 0 ? const Color(0x99383838) : const Color(0xFF2C2C2C),
              radius: 22,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              builder: (context, c) => Row(
                spacing: 12,
                children: [
                  Icon(Icons.search_rounded, size: 22, color: c.focused ? c.fg : Colors.white60),
                  Expanded(
                    child: Text(
                      widget.search.text.isEmpty ? 'Buscar ou colar link' : widget.search.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, color: widget.search.text.isEmpty ? c.muted : c.fg),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_editing)
            TvFieldKeys(
              isEmpty: () => widget.search.text.isEmpty,
              child: TextField(
                controller: widget.search,
                focusNode: _field,
                autocorrect: false,
                textInputAction: TextInputAction.search,
                onChanged: widget.onTyping,
                onEditingComplete: () {}, // vazio, continua no campo
                onSubmitted: (t) {
                  if (t.trim().isEmpty) return;
                  stopEditing();
                  widget.onSubmit(t);
                },
                style: const TextStyle(fontSize: 15),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Buscar ou colar link',
                  filled: true,
                  fillColor: const Color(0xFF2C2C2C),
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  prefixIconConstraints: const BoxConstraints(minWidth: 50, minHeight: 44),
                  prefixIcon: const Icon(Icons.search_rounded, size: 22, color: Colors.white60),
                  enabledBorder: _fieldBorder,
                  focusedBorder: _fieldBorder,
                ),
              ),
            ),
        ],
      ),
    );
  }

  static final _fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(22),
    borderSide: const BorderSide(color: Colors.white, width: 2),
  );

  /// Só o ícone; o nome aparece ao lado quando o controle está nele.
  Widget _item(int i, FocusNode node, VoidCallback onFocus) {
    final item = widget.items[i];
    final selected = i == widget.selected;
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: FocusTile(
        focusNode: node,
        onFocus: onFocus,
        onTap: () => widget.onSelect(i),
        radius: 22,
        padding: const EdgeInsets.all(10),
        builder: (context, c) => Semantics(
          label: item.label,
          child: AnimatedSize(
            duration: Motion.fast,
            curve: Motion.curve,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Aba aberta: ícone cheio, no amarelo do símbolo.
                Icon(
                  selected ? item.selectedIcon : item.icon,
                  size: 24,
                  color: c.focused
                      ? c.fg
                      : selected
                      ? accent
                      : Colors.white70,
                ),
                if (c.focused)
                  Padding(
                    padding: const EdgeInsets.only(left: 8, right: 6),
                    child: ExcludeSemantics(
                      child: Text(
                        item.label,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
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
