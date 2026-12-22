import 'package:material_ui/material_ui.dart';

// Quando qualquer coisa se move, o Flutter redesenha a janela inteira. Por isso
// o que custa caro por quadro (desfoque do fundo, dezenas de sombras borradas)
// fica fora de todas as telas, e não só da TV.

/// Fundo dos painéis: escuro, quase sólido. Já foi vidro fosco, mas o desfoque
/// refazia a conta a cada quadro (sobre vídeo, o tempo todo).
class PanelSurface extends StatelessWidget {
  const PanelSurface({super.key, required this.radius, required this.child});

  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xF01A1A1A),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: child,
    );
  }
}

/// Navegação do controle: rola até o item com animação. O padrão do Flutter
/// salta direto para ele quando está fora da tela.
class TvTraversalPolicy extends ReadingOrderTraversalPolicy {
  TvTraversalPolicy() : super(requestFocusCallback: _request);

  static const duration = Duration(milliseconds: 240);

  static void _request(
    FocusNode node, {
    ScrollPositionAlignmentPolicy? alignmentPolicy,
    double? alignment,
    Duration? duration,
    Curve? curve,
  }) {
    node.requestFocus();
    final context = node.context;
    if (context == null) return;
    Scrollable.ensureVisible(
      context,
      alignment: alignment ?? 1,
      alignmentPolicy: alignmentPolicy ?? ScrollPositionAlignmentPolicy.explicit,
      duration: TvTraversalPolicy.duration,
      curve: Curves.easeOutCubic,
    );
  }
}
