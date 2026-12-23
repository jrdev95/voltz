import 'package:flutter/widgets.dart';

import '../util/tv.dart';

/// Uma fileira de capas, para o controle da TV entrar nela sempre pela
/// primeira. Sozinha, a seta iria para a capa mais perto na tela, que muda
/// conforme a fileira já foi rolada para o lado.
class TvShelf extends StatefulWidget {
  const TvShelf({super.key, required this.scroll, required this.first, required this.child});

  final ScrollController scroll;

  /// Foco da primeira capa.
  final FocusNode first;
  final Widget child;

  static final _mounted = <_TvShelfState>{};

  /// A fileira mais alta na tela.
  static _TvShelfState? get _top {
    _TvShelfState? best;
    var bestY = double.infinity;
    for (final s in _mounted) {
      final box = s.context.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final y = box.localToGlobal(Offset.zero).dy;
      if (y < bestY) (best, bestY) = (s, y);
    }
    return best;
  }

  /// Foca a primeira capa da primeira fileira. `false` se não há nenhuma.
  static bool enter() {
    final shelf = _top;
    if (shelf == null) return false;
    final w = shelf.widget;
    if (w.scroll.hasClients) w.scroll.jumpTo(0);
    // Rolada para longe, a primeira capa só volta a existir no próximo quadro.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (shelf.mounted) w.first.requestFocus();
    });
    WidgetsBinding.instance.scheduleFrame();
    return true;
  }

  /// O foco subiu para o banner: a primeira fileira volta ao começo.
  static void rewind() {
    final scroll = _top?.widget.scroll;
    if (scroll == null || !scroll.hasClients || scroll.offset == 0) return;
    scroll.animateTo(0, duration: TvTraversalPolicy.duration, curve: Curves.easeOutCubic);
  }

  @override
  State<TvShelf> createState() => _TvShelfState();
}

class _TvShelfState extends State<TvShelf> {
  @override
  void initState() {
    super.initState();
    TvShelf._mounted.add(this);
  }

  @override
  void dispose() {
    TvShelf._mounted.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
