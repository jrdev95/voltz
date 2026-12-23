import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

/// Logo do título enquanto o vídeo carrega: apagado e pulsando, vai ganhando
/// cor da esquerda para a direita conforme o carregamento avança.
class LoadingLogo extends StatefulWidget {
  const LoadingLogo({
    super.key,
    required this.title,
    this.logo,
    required this.progress,
    this.maxSize = const Size(520, 220),
    this.fontSize = 54,
  });

  final String title;

  /// Imagem do logo (addon). Sem ela, usa o nome em letras grandes.
  final String? logo;

  /// 0 a 1.
  final double progress;
  final Size maxSize;

  /// Do nome, quando não há logo.
  final double fontSize;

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

  static const _grayscale = ColorFilter.matrix([
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final logo = _titleLogo(widget.title, widget.logo, widget.fontSize);
    return ConstrainedBox(
      constraints: BoxConstraints.loose(widget.maxSize),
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

/// Imagem do logo ou, sem ela, o nome em letras grandes.
Widget _titleLogo(String title, String? logo, double fontSize) {
  final text = Text(
    title,
    textAlign: TextAlign.center,
    maxLines: 3,
    style: TextStyle(color: Colors.white, fontSize: fontSize, fontWeight: FontWeight.w900, height: 1.05),
  );
  if (logo == null) return text;
  return Image.network(
    logo,
    fit: BoxFit.contain,
    errorBuilder: (_, _, _) => text,
    // Até a imagem chegar, fica o nome (sem "pular" de tamanho).
    frameBuilder: (context, child, frame, sync) => frame == null && !sync ? text : child,
  );
}

/// O vídeo parou para carregar: o mesmo logo do carregamento inicial, menor e
/// sobre a cena congelada, enchendo até o vídeo poder voltar.
class BufferingLogo extends StatefulWidget {
  const BufferingLogo({
    super.key,
    required this.title,
    this.logo,
    required this.player,
    required this.visible,
  });

  final String title;
  final String? logo;
  final Player player;

  /// O preenchimento já conta antes de o logo aparecer.
  final bool visible;

  @override
  State<BufferingLogo> createState() => _BufferingLogoState();
}

class _BufferingLogoState extends State<BufferingLogo> {
  late final StreamSubscription<double> _sub;

  /// 0 a 1, só para a frente. Vem do mpv: quanto do necessário para voltar a
  /// tocar já chegou.
  double _progress = 0.03;

  @override
  void initState() {
    super.initState();
    // 100% aqui ainda é o valor de antes de o vídeo parar.
    final now = widget.player.state.bufferingPercentage;
    if (now < 100) _progress = math.max(_progress, now / 100);
    _sub = widget.player.stream.bufferingPercentage.listen((v) {
      if (v / 100 > _progress) setState(() => _progress = v / 100);
    });
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedOpacity(
      opacity: widget.visible ? 1 : 0,
      duration: const Duration(milliseconds: 300),
      // Separado: pulsar não repinta os controles.
      child: RepaintBoundary(
        child: LoadingLogo(
          title: widget.title,
          logo: widget.logo,
          progress: _progress,
          maxSize: const Size(340, 130),
          fontSize: 38,
        ),
      ),
    ),
  );
}
