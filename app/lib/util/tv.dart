import 'dart:ui' show ImageFilter;

import 'package:flutter/widgets.dart';

import 'device.dart';

// O processador gráfico de uma TV é bem mais fraco que o de um celular. Aqui
// ficam os atalhos do "modo leve": na TV, o que custa caro por quadro
// (desfoque, sombra borrada) sai; nos outros aparelhos nada muda.

/// Sombras: nenhuma na TV (sobre o fundo escuro quase não aparecem).
List<BoxShadow>? softShadow(List<BoxShadow> shadows) => Device.isTv ? null : shadows;

/// Vidro fosco. Na TV, um fundo quase sólido no lugar do desfoque, que
/// refaria a conta da tela inteira a cada quadro (ainda pior sobre vídeo).
class Frosted extends StatelessWidget {
  const Frosted({super.key, required this.sigma, required this.radius, required this.child});

  final double sigma;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (Device.isTv) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xD9101117),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: child,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: child,
      ),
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
