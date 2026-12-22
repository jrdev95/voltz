import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Liga o medidor de quadros (Ajustes > Sobre). Volta desligado ao reabrir.
final showFrameMeter = ValueNotifier(false);

/// Mostra num canto quanto o aparelho leva para montar e desenhar cada quadro,
/// e quantos passaram do tempo. Sem ele, "está lento" não diz onde.
class FrameMeter extends StatelessWidget {
  const FrameMeter({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      textDirection: TextDirection.ltr,
      fit: StackFit.expand,
      children: [
        child,
        ValueListenableBuilder(
          valueListenable: showFrameMeter,
          builder: (_, on, _) => on ? const _Meter() : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _Meter extends StatefulWidget {
  const _Meter();

  @override
  State<_Meter> createState() => _MeterState();
}

class _MeterState extends State<_Meter> {
  final _frames = <FrameTiming>[];
  String _text = 'mova a tela para medir';

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_onFrames);
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onFrames);
    super.dispose();
  }

  /// O motor avisa cerca de uma vez por segundo, e só quando há quadros novos.
  void _onFrames(List<FrameTiming> timings) {
    // Um quadro só é este texto se atualizando: não mede nada.
    if (timings.length < 5) return;
    _frames.addAll(timings);
    if (_frames.length > 120) _frames.removeRange(0, _frames.length - 120);
    double mean(Duration Function(FrameTiming) f) =>
        _frames.fold<int>(0, (n, t) => n + f(t).inMicroseconds) / _frames.length / 1000;
    final slow = _frames
        .where((t) => t.buildDuration.inMilliseconds > 16 || t.rasterDuration.inMilliseconds > 16)
        .length;
    final span =
        timings.last.timestampInMicroseconds(FramePhase.rasterFinish) -
        timings.first.timestampInMicroseconds(FramePhase.rasterFinish);
    final fps = span <= 0 ? 0 : (timings.length - 1) * 1000000 / span;
    String ms(double v) => v.toStringAsFixed(1).replaceAll('.', ',');
    setState(() {
      _text =
          '${fps.round()} qps · monta ${ms(mean((t) => t.buildDuration))} ms · '
          'desenha ${ms(mean((t) => t.rasterDuration))} ms · '
          'lentos ${(100 * slow / _frames.length).round()}%';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: 16,
      bottom: 16,
      child: IgnorePointer(
        child: RepaintBoundary(
          child: DecoratedBox(
            decoration: BoxDecoration(color: const Color(0xE6000000), borderRadius: BorderRadius.circular(8)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                _text,
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  color: Color(0xFFFFFFFF),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
