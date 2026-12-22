import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart' show Ticker, TickerProvider;
import 'package:flutter/widgets.dart';

import '../util/wheel_spring.dart';

/// Rolagem macia com a roda do mouse. O padrão do Flutter salta para a posição
/// nova a cada passo da roda; aqui a lista desliza até lá, e girar mais só
/// empurra o destino. Toque, touchpad, teclado e arrasto continuam como eram.
class SmoothScrollController extends ScrollController {
  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return _SmoothPosition(
      physics: physics,
      context: context,
      initialPixels: initialScrollOffset,
      keepScrollOffset: keepScrollOffset,
      oldPosition: oldPosition,
    );
  }
}

class _SmoothPosition extends ScrollPositionWithSingleContext {
  _SmoothPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
  });

  /// Abaixo disso é touchpad ou roda de alta resolução, que já vem macio.
  static const double _wheelStep = 20;

  @override
  void pointerScroll(double delta) {
    final current = activity;
    final running = current is _WheelActivity ? current : null;
    if (delta.abs() < _wheelStep) {
      super.pointerScroll(delta);
      return;
    }
    // Girou para o mesmo lado: soma ao destino. Virou: responde na hora.
    final sameWay = running != null && (running.spring.target - pixels) * delta > 0;
    final from = sameWay ? running.spring.target : pixels;
    final target = (from + delta).clamp(minScrollExtent, maxScrollExtent);
    if (target == pixels) return;
    updateUserScrollDirection(delta > 0 ? ScrollDirection.reverse : ScrollDirection.forward);
    if (running != null) {
      running.spring.target = target;
    } else {
      beginActivity(
        _WheelActivity(this, WheelSpring(pixels, target), context.devicePixelRatio, context.vsync),
      );
    }
  }
}

class _WheelActivity extends ScrollActivity {
  _WheelActivity(super.delegate, this.spring, this.pixelRatio, TickerProvider vsync) {
    _ticker = vsync.createTicker(_tick)..start();
  }

  final WheelSpring spring;
  final double pixelRatio;
  late final Ticker _ticker;
  Duration? _last;

  void _tick(Duration elapsed) {
    final last = _last;
    _last = elapsed;
    // O primeiro quadro já se move, para não parecer atrasado.
    final dt = last == null ? 1 / 120 : (elapsed - last).inMicroseconds / 1e6;
    spring.step(dt);
    // Sempre em pixels inteiros da tela: no meio de dois, o texto é arredondado
    // e as imagens não, e um treme em relação ao outro.
    final overflow = delegate.setPixels((spring.position * pixelRatio).round() / pixelRatio);
    if (overflow.abs() > 0.01) {
      delegate.goIdle(); // chegou ao fim da lista
    } else if (spring.done) {
      delegate.goBallistic(0);
    }
  }

  @override
  void resetActivity() => delegate.goBallistic(velocity);

  /// Sem isso, cada capa que passa sob o mouse cresceria e buscaria detalhes.
  @override
  bool get shouldIgnorePointer => true;

  @override
  bool get isScrolling => true;

  @override
  double get velocity => spring.velocity;

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}
