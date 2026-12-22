import 'package:material_ui/material_ui.dart';

import 'device.dart';

// Quando qualquer coisa se move, o Flutter redesenha a janela inteira. Por isso
// o que custa caro por quadro (desfoque do fundo, dezenas de sombras borradas)
// fica fora de todas as telas, e não só da TV.

/// Sombra colorida do item em destaque: no máximo uma na tela. Nenhuma na TV,
/// que já usa o contorno.
List<BoxShadow>? glow(bool active, Color color) => Device.isTv || !active
    ? null
    : [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 24, offset: const Offset(0, 6))];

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
        color: const Color(0xF0141519),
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
