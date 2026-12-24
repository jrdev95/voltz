import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../src/rust/api/catalog.dart';
import '../util/device.dart';
import '../util/tv.dart';
import 'catalog_row_view.dart';
import 'common.dart';
import 'tv_shelf.dart';
import '../util/fonts.dart';

/// Destaque no topo da tela inicial, em tela cheia: fundo grande, logo do
/// título, ano/duração/gêneros, sinopse e botões. Troca sozinho; embaixo à
/// direita, setas, barrinhas de progresso e pausa.
class FeaturedBanner extends StatefulWidget {
  const FeaturedBanner({
    this.focusNode,
    super.key,
    required this.items,
    required this.height,
    this.bottomInset = 20,
  });

  /// Só itens com imagem de fundo (quem chama já filtra).
  final List<MetaItem> items;

  /// TV: o foco do botão Assistir, para o menu descer nele.
  final FocusNode? focusNode;
  final double height;

  /// Espaço embaixo reservado para o que sobe por cima do destaque (fileiras).
  final double bottomInset;

  @override
  State<FeaturedBanner> createState() => _FeaturedBannerState();
}

class _FeaturedBannerState extends State<FeaturedBanner> {
  static const _interval = Duration(seconds: 9);

  /// Quanto falta para trocar (0 a 1), a passos: uma animação contínua faria a
  /// placa de vídeo redesenhar a janela inteira a cada quadro, o tempo todo.
  final _clock = ValueNotifier(0.0);
  static const _step = Duration(milliseconds: 250);
  Timer? _clockTimer;
  bool _tabVisible = true;

  void _tick(Timer _) {
    if (_paused || !_tabVisible) return;
    // Janela minimizada ou atrás de outra: espera.
    final life = WidgetsBinding.instance.lifecycleState;
    if (life != null && life != AppLifecycleState.resumed) return;
    // Rolou para as fileiras: ninguém está vendo o banner.
    final position = Scrollable.maybeOf(context)?.position;
    if (position != null && position.pixels > widget.height * 0.8) return;
    final next = _clock.value + _step.inMilliseconds / _interval.inMilliseconds;
    next >= 1 ? _go(1) : _clock.value = next;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Falso com outra aba, um título ou um vídeo por cima.
    _tabVisible = TickerMode.valuesOf(context).enabled;
  }

  /// TV: troca só com o foco no banner, e sem barrinhas.
  Timer? _tvTimer;

  int _index = 0;
  bool _paused = false;

  /// Página completa de cada destaque (logo, duração, gêneros), quando chega.
  final _details = <String, MetaDetail>{};

  @override
  void initState() {
    super.initState();
    _loadDetail(_index);
    _loadDetail(_index + 1);
    if (widget.items.length > 1 && !Device.isTv) _clockTimer = Timer.periodic(_step, _tick);
  }

  @override
  void dispose() {
    _tvTimer?.cancel();
    _clockTimer?.cancel();
    _clock.dispose();
    super.dispose();
  }

  /// Usa o cache do core: depois da primeira vez, abrir o título é instantâneo.
  Future<void> _loadDetail(int i) async {
    final item = widget.items[i % widget.items.length];
    if (_details.containsKey(item.id)) return;
    try {
      final d = await meta(kind: item.kind, id: item.id);
      if (mounted) setState(() => _details[item.id] = d);
    } catch (_) {
      // Sem a página completa, o banner usa o que veio no catálogo.
    }
  }

  void _go(int delta) {
    final n = widget.items.length;
    if (n < 2) return;
    setState(() => _index = (_index + delta + n) % n);
    _loadDetail(_index + 1);
    _clock.value = 0;
  }

  void _jump(int i) => _go(i - _index);

  void _onButtonsFocus(bool focused) {
    if (!Device.isTv) return;
    _tvTimer?.cancel();
    if (!focused) return;
    TvShelf.rewind();
    _tvTimer = Timer.periodic(const Duration(seconds: 12), (_) => _go(1));
    // Voltou das fileiras: mostra o banner inteiro, não só os botões.
    Scrollable.maybeOf(context)?.position
        .animateTo(0, duration: TvTraversalPolicy.duration, curve: Curves.easeOutCubic);
  }

  /// Para baixo: a primeira capa da primeira fileira.
  KeyEventResult _onButtonsKey(FocusNode _, KeyEvent e) =>
      Device.isTv && e is! KeyUpEvent && e.logicalKey == LogicalKeyboardKey.arrowDown && TvShelf.enter()
      ? KeyEventResult.handled
      : KeyEventResult.ignored;

  void _togglePause() => setState(() => _paused = !_paused);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = widget.items[_index];
    final detail = _details[item.id];
    final bg = theme.scaffoldBackgroundColor;
    final heroTag = 'banner/${item.kind}/${item.id}';

    return SizedBox(
      height: widget.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Termina antes do fim: a última faixa é só o fundo sólido. Encostada
          // na borda, a imagem vazava numa linha fina ao rolar.
          Positioned.fill(
            bottom: 8,
            child: AnimatedSwitcher(
              duration: Device.isTv ? Motion.medium : Motion.slow,
              switchInCurve: Motion.curve,
              child: NetImage(
                key: ValueKey(item.id),
                url: detail?.background ?? item.background,
                alignment: Alignment.topCenter,
                icon: Icons.image,
              ),
            ),
          ),
          // Escurece à esquerda (texto) e embaixo (fileiras).
          FractionallySizedBox(
            widthFactor: 0.7,
            alignment: Alignment.centerLeft,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [bg.withValues(alpha: 0.92), bg.withValues(alpha: 0.55), bg.withValues(alpha: 0)],
                  stops: const [0, 0.54, 1],
                ),
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                // Chega ao fundo sólido antes da borda: sem emenda/linha no fim da imagem.
                colors: [
                  bg.withValues(alpha: 0.45),
                  bg.withValues(alpha: 0),
                  bg.withValues(alpha: 0.35),
                  bg,
                  bg,
                ],
                stops: const [0, 0.25, 0.68, 0.94, 1],
              ),
            ),
          ),
          Positioned(
            left: RowInset.of(context),
            right: isCompact(context) ? 20 : 56,
            bottom:
                widget.bottomInset +
                (isCompact(context)
                    ? 0
                    : Device.isTv
                    ? 12
                    : 40),
            // Botões fora da troca animada: na TV, o foco fica neles enquanto
            // os destaques passam. Lá a troca só acontece com o foco ali.
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onFocusChange: _onButtonsFocus,
              onKeyEvent: _onButtonsKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: Motion.medium,
                    layoutBuilder: (current, previous) =>
                        Stack(alignment: Alignment.bottomLeft, children: [...previous, ?current]),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween(begin: const Offset(-0.02, 0), end: Offset.zero).animate(animation),
                        child: child,
                      ),
                    ),
                    child: KeyedSubtree(
                      key: ValueKey('${item.id}/${detail != null}'),
                      child: _Info(item: item, detail: detail),
                    ),
                  ),
                  SizedBox(height: Device.isTv ? 18 : 26),
                  _Buttons(focusNode: widget.focusNode, onWatch: () => openDetail(context, item, heroTag)),
                ],
              ),
            ),
          ),
          // Sem espaço no celular em pé, e na TV: lá só a troca automática.
          if (widget.items.length > 1 && !isCompact(context) && !Device.isTv)
            Positioned(
              right: 40,
              bottom: widget.bottomInset,
              // Separado: as barrinhas avançam sem repintar o destaque.
              child: RepaintBoundary(
                child: _Pager(
                  count: widget.items.length,
                  index: _index,
                  clock: _clock,
                  paused: _paused,
                  onPrev: () => _go(-1),
                  onNext: () => _go(1),
                  onJump: _jump,
                  onTogglePause: _togglePause,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info({required this.item, required this.detail});

  final MetaItem item;
  final MetaDetail? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final d = detail;
    final title = Text(
      item.name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style:
          (Device.isPhone && !isWide(context) ? theme.textTheme.displayMedium : theme.textTheme.displaySmall)
              ?.copyWith(fontWeight: FontWeight.w800, height: 1.05),
    );
    final year = d?.releaseInfo ?? item.releaseInfo;
    final bold = theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 600),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: Device.isTv ? 340 : 420,
              // Tela baixa: um logo alto encostaria no menu.
              maxHeight: Device.isTv
                  ? 76
                  : MediaQuery.sizeOf(context).height < 640
                  ? 90
                  : 140,
            ),
            child: d?.logo == null
                ? title
                : Image.network(
                    d!.logo!,
                    fit: BoxFit.contain,
                    alignment: Alignment.centerLeft,
                    errorBuilder: (_, _, _) => title,
                  ),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 26,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (year != null && year.isNotEmpty) Text(year, style: bold),
              if (d?.runtime != null) Text(d!.runtime!, style: bold),
              if (d != null && d.genres.isNotEmpty)
                Text(
                  d.genres.take(3).join(', '),
                  style: theme.textTheme.titleSmall?.copyWith(color: Colors.white70),
                ),
              if (d == null) Text(kindLabel(item.kind), style: theme.textTheme.titleSmall),
            ],
          ),
          if ((d?.description ?? item.description) != null) ...[
            const SizedBox(height: 14),
            Text(
              d?.description ?? item.description!,
              maxLines: Device.isTv ? 2 : 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge?.copyWith(
                height: 1.55,
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Buttons extends StatelessWidget {
  const _Buttons({required this.focusNode, required this.onWatch});

  final FocusNode? focusNode;
  final VoidCallback onWatch;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        FilledButton.icon(
          focusNode: focusNode,
          autofocus: Device.isTv,
          style: FilledButton.styleFrom(
            minimumSize: Size(0, Device.isPhone && !isWide(context) ? 54 : 48),
            padding: const EdgeInsets.symmetric(horizontal: 28),
            textStyle: appText(size: 16, weight: FontWeight.w700),
          ),
          onPressed: onWatch,
          icon: const Icon(Icons.play_arrow_rounded, size: 26),
          label: const Text('Assistir'),
        ),
        const SizedBox(width: 12),
        if (Device.isPhone && !isWide(context))
          _RoundButton(icon: Icons.info_outline_rounded, tooltip: 'Detalhes', onPressed: onWatch),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.tooltip, required this.onPressed, this.size = 54});

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: Device.isAndroid ? 0.12 : 0),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox.square(
            dimension: size,
            child: Icon(icon, color: Colors.white, size: size * 0.42),
          ),
        ),
      ),
    );
  }
}

/// Setas, barrinhas (a atual enche até trocar) e pausa.
class _Pager extends StatelessWidget {
  const _Pager({
    required this.count,
    required this.index,
    required this.clock,
    required this.paused,
    required this.onPrev,
    required this.onNext,
    required this.onJump,
    required this.onTogglePause,
  });

  final int count;
  final int index;
  final ValueListenable<double> clock;
  final bool paused;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final ValueChanged<int> onJump;
  final VoidCallback onTogglePause;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _RoundButton(icon: Icons.chevron_left_rounded, tooltip: 'Anterior', onPressed: onPrev, size: 42),
        const SizedBox(width: 14),
        for (var i = 0; i < count; i++)
          GestureDetector(
            onTap: () => onJump(i),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 10),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: SizedBox(
                    width: 30,
                    height: 4,
                    child: AnimatedBuilder(
                      animation: clock,
                      builder: (context, _) => LinearProgressIndicator(
                        value: i < index ? 1 : (i == index ? clock.value : 0),
                        backgroundColor: Colors.white24,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(width: 14),
        _RoundButton(icon: Icons.chevron_right_rounded, tooltip: 'Próximo', onPressed: onNext, size: 42),
        const SizedBox(width: 8),
        _RoundButton(
          icon: paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
          tooltip: paused ? 'Continuar' : 'Pausar',
          onPressed: onTogglePause,
          size: 42,
        ),
      ],
    );
  }
}
