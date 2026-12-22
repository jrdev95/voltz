import 'package:material_ui/material_ui.dart';

/// Logo do título enquanto o vídeo carrega: apagado e pulsando, vai ganhando
/// cor da esquerda para a direita conforme o carregamento avança.
class LoadingLogo extends StatefulWidget {
  const LoadingLogo({super.key, required this.title, this.logo, required this.progress});

  final String title;

  /// Imagem do logo (addon). Sem ela, usa o nome em letras grandes.
  final String? logo;

  /// 0 a 1.
  final double progress;

  @override
  State<LoadingLogo> createState() => _LoadingLogoState();
}

class _LoadingLogoState extends State<LoadingLogo> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Widget _logo() {
    final text = Text(
      widget.title,
      textAlign: TextAlign.center,
      maxLines: 3,
      style: const TextStyle(color: Colors.white, fontSize: 54, fontWeight: FontWeight.w900, height: 1.05),
    );
    final logo = widget.logo;
    if (logo == null) return text;
    return Image.network(
      logo,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => text,
      // Até a imagem chegar, fica o nome (sem "pular" de tamanho).
      frameBuilder: (context, child, frame, sync) => frame == null && !sync ? text : child,
    );
  }

  static const _grayscale = ColorFilter.matrix([
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final logo = _logo();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520, maxHeight: 220),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: widget.progress.clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (context, progress, _) => AnimatedBuilder(
          animation: _pulse,
          builder: (context, _) {
            final t = Curves.easeInOut.transform(_pulse.value);
            return Stack(
              alignment: Alignment.center,
              children: [
                // Base apagada (cinza), pulsando.
                Opacity(
                  opacity: 0.18 + 0.22 * t,
                  child: ColorFiltered(colorFilter: _grayscale, child: logo),
                ),
                // Parte já carregada, em cor.
                ClipRect(
                  clipper: _ProgressClipper(progress),
                  child: Opacity(opacity: 0.8 + 0.2 * t, child: logo),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ProgressClipper extends CustomClipper<Rect> {
  const _ProgressClipper(this.progress);

  final double progress;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * progress, size.height);

  @override
  bool shouldReclip(_ProgressClipper old) => old.progress != progress;
}
