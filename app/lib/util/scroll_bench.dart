import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../widgets/smooth_scroll.dart';
import 'paced_binding.dart';

/// Mede a rolagem sozinho (installer/medir-rolagem.ps1): espera a tela
/// carregar, rola para baixo e para cima, grava os tempos num arquivo e fecha.
class ScrollBench {
  ScrollBench._(this.file, this.name, this.empty);

  final String file;
  final String name;

  /// Mede uma lista só com texto e cores: o melhor que o motor consegue.
  final bool empty;

  static ScrollBench? fromArgs(List<String> args) {
    String? value(String key) {
      final prefix = '--$key=';
      for (final a in args) {
        if (a.startsWith(prefix)) return a.substring(prefix.length);
      }
      return null;
    }

    final file = value('medir');
    if (file == null) return null;
    maxFluidity.value = !args.contains('--equilibrada');
    return ScrollBench._(file, value('nome') ?? '', args.contains('--vazia'));
  }

  static const _seconds = 9;

  Future<void> run() async {
    await Future<void>.delayed(Duration(seconds: empty ? 3 : 9));
    final position = _find();
    if (position == null) return _finish({'erro': 'nenhuma lista para rolar'});
    final frames = <FrameTiming>[];
    void onFrames(List<FrameTiming> t) => frames.addAll(t);
    SchedulerBinding.instance.addTimingsCallback(onFrames);
    // Como a roda girando sem parar, trocando de lado a cada 1,5 s.
    final clock = Stopwatch()..start();
    while (clock.elapsed.inSeconds < _seconds) {
      final down = (clock.elapsedMilliseconds ~/ 1500).isEven;
      position.pointerScroll(down ? 100 : -100);
      await Future<void>.delayed(const Duration(milliseconds: 70));
    }
    // O motor entrega os tempos em lotes.
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    SchedulerBinding.instance.removeTimingsCallback(onFrames);
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    List<int> gaps(FramePhase p) => [
      for (var i = 1; i < frames.length; i++)
        frames[i].timestampInMicroseconds(p) - frames[i - 1].timestampInMicroseconds(p),
    ];
    _finish({
      'hz': view.display.refreshRate,
      'tela': '${view.physicalSize.width.round()}x${view.physicalSize.height.round()}',
      'escala': view.devicePixelRatio,
      'quadros': frames.length,
      'segundos': _seconds,
      'lista': position.maxScrollExtent.round(),
      'monta': _stats([for (final f in frames) f.buildDuration.inMicroseconds]),
      'desenha': _stats([for (final f in frames) f.rasterDuration.inMicroseconds]),
      'espera': _stats([for (final f in frames) f.vsyncOverhead.inMicroseconds]),
      'total': _stats([for (final f in frames) f.totalSpan.inMicroseconds]),
      'entre_vsync': _stats(gaps(FramePhase.vsyncStart)),
      'entre_prontos': _stats(gaps(FramePhase.rasterFinish)),
      'exemplo_vsync': gaps(FramePhase.vsyncStart).skip(200).take(80).toList(),
      'exemplo_prontos': gaps(FramePhase.rasterFinish).skip(200).take(80).toList(),
    });
  }

  static Map<String, double> _stats(List<int> v) {
    if (v.isEmpty) return const {};
    final s = [...v]..sort();
    double at(double f) => s[((s.length - 1) * f).round()] / 1000;
    return {'p50': at(0.5), 'p90': at(0.9), 'p95': at(0.95), 'p99': at(0.99), 'max': at(1)};
  }

  /// A lista vertical mais comprida da tela.
  static ScrollPosition? _find() {
    ScrollPosition? best;
    void visit(Element e) {
      if (e is StatefulElement && e.state is ScrollableState) {
        final s = e.state as ScrollableState;
        if (axisDirectionToAxis(s.axisDirection) == Axis.vertical &&
            s.position.hasContentDimensions &&
            s.position.maxScrollExtent > (best?.maxScrollExtent ?? 300)) {
          best = s.position;
        }
      }
      e.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(visit);
    return best;
  }

  void _finish(Map<String, Object> result) {
    File(file)
        .writeAsStringSync('${jsonEncode({'nome': name, ...result})}\n', mode: FileMode.append, flush: true);
    exit(0);
  }
}

/// A lista vazia de [ScrollBench.empty].
class BenchList extends StatefulWidget {
  const BenchList({super.key});

  @override
  State<BenchList> createState() => _BenchListState();
}

class _BenchListState extends State<BenchList> {
  final _scroll = SmoothScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: const Color(0xFF141414),
        child: ListView.builder(
          controller: _scroll,
          itemExtent: 120,
          itemCount: 60,
          itemBuilder: (_, i) => Padding(
            padding: const EdgeInsets.all(12),
            child: ColoredBox(
              color: Color(0xFF202020 + (i % 5) * 0x101010),
              child: Center(child: Text('Linha $i')),
            ),
          ),
        ),
      ),
    );
  }
}
