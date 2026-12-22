import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../util/device.dart';
import '../util/tv.dart';

/// Área clicável que funciona com mouse, toque, teclado e controle remoto.
///
/// `onHighlight` avisa quando o item está em destaque: mouse em cima, ou
/// foco do teclado / controle da TV. Quem usa decide como mostrar.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onTap,
    this.onLongPress,
    this.onHighlight,
    this.focusNode,
    this.behavior,
    required this.child,
  });

  /// `null` desativa (sem foco e sem cursor de clique).
  final VoidCallback? onTap;

  /// Toque longo, ou segurar OK no controle.
  final VoidCallback? onLongPress;
  final ValueChanged<bool>? onHighlight;
  final FocusNode? focusNode;
  final HitTestBehavior? behavior;
  final Widget child;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _hovered = false;
  bool _focused = false;
  bool _keyHeld = false;
  bool _longFired = false;

  void _emit() => widget.onHighlight?.call(_hovered || _focused);

  void _onFocus(bool focused) {
    _focused = focused;
    _emit();
    // TV: traz o item para o meio da tela, para o título não ficar cortado.
    if (focused && Device.isTv && Scrollable.maybeOf(context) != null) {
      Scrollable.ensureVisible(
        context,
        alignment: 0.5,
        duration: TvTraversalPolicy.duration,
        curve: Curves.easeOutCubic,
      );
    }
  }

  static bool _isOk(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.gameButtonA;

  /// Só quando existe ação de segurar: decide entre toque e toque longo ao
  /// soltar a tecla.
  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (widget.onLongPress == null || !_isOk(e.logicalKey)) return KeyEventResult.ignored;
    if (e is KeyDownEvent) {
      _keyHeld = true;
      _longFired = false;
    } else if (e is KeyRepeatEvent) {
      if (_keyHeld && !_longFired) {
        _longFired = true;
        widget.onLongPress!();
      }
    } else if (e is KeyUpEvent) {
      final tap = _keyHeld && !_longFired;
      _keyHeld = false;
      if (tap) widget.onTap?.call();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: FocusableActionDetector(
        enabled: widget.onTap != null,
        focusNode: widget.focusNode,
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) {
          _hovered = v;
          _emit();
        },
        onShowFocusHighlight: _onFocus,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: widget.behavior,
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Contorno branco do item em foco na TV (`null` fora dela).
Decoration? tvRing(bool active, double radius) => !Device.isTv || !active
    ? null
    : BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: const Color(0xFFFFFFFF), width: 3),
      );
