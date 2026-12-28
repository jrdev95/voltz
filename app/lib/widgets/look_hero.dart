import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../src/rust/api/catalog.dart';
import '../util/cover_color.dart';
import '../util/fonts.dart';
import '../util/look.dart';
import 'catalog_row_view.dart';
import 'common.dart';
import 'look_surface.dart';
import 'mobile_hero.dart' show heroFacts;

/// O destaque da tela inicial nos visuais Material, HyperOS e Nothing.
/// [onCover] recebe a capa em que a pessoa parou, para o app pegar as cores.
class LookHero extends StatefulWidget {
  const LookHero({super.key, required this.items, required this.onCover});

  final List<MetaItem> items;
  final ValueChanged<String?> onCover;

  @override
  State<LookHero> createState() => _LookHeroState();
}

class _LookHeroState extends State<LookHero> {
  final _pages = PageController();
  int _index = 0;
  Timer? _settle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _report();
    });
    _prepare(1);
  }

  @override
  void dispose() {
    _settle?.cancel();
    _pages.dispose();
    super.dispose();
  }

  MetaItem get _item => widget.items[_index];

  void _report() => widget.onCover(_item.poster ?? _item.background);

  /// Deixa as cores da próxima capa prontas, para a troca começar na hora.
  void _prepare(int i) {
    if (!appLook.value.followsCover || i >= widget.items.length) return;
    final url = widget.items[i].poster ?? widget.items[i].background;
    if (url != null && url.isNotEmpty) CoverTint.of(url).ignore();
  }

  void _moved(int i) {
    if (i == _index || i < 0 || i >= widget.items.length) return;
    setState(() => _index = i);
    // Só quando parar: passar rápido não redesenha as cores a cada capa.
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 140), _report);
    _prepare(i + 1);
  }

  void _open(MetaItem item) => openDetail(context, item, 'destaque/${item.kind}/${item.id}');

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return switch (look.kind) {
      AppLook.material => _material(context, look),
      AppLook.hyper => _hyper(context, look),
      _ => _nothing(context, look),
    };
  }

  Widget _cover(MetaItem item) =>
      NetImage(url: item.poster ?? item.background, alignment: Alignment.topCenter);

  Widget _title(Look look, double size, {TextAlign align = TextAlign.start}) => AnimatedSwitcher(
    duration: Motion.fast,
    layoutBuilder: (child, old) => Stack(alignment: Alignment.topLeft, children: [...old, ?child]),
    child: Text(
      _item.name,
      key: ValueKey(_item.id),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: look.display(size).copyWith(color: Colors.white),
    ),
  );

  Widget _facts(Look look) => Text(
    heroFacts(_item),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(color: look.muted, fontSize: 14, height: 1.4),
  );

  Widget _play(Look look, double height) => FilledButton.icon(
    style: FilledButton.styleFrom(
      backgroundColor: look.play,
      foregroundColor: look.onPlay,
      minimumSize: Size.fromHeight(height),
      textStyle: appText(size: 17, weight: FontWeight.w700),
    ),
    onPressed: () => _open(_item),
    icon: const Icon(Icons.play_arrow_rounded, size: 26),
    label: const Text('Assistir'),
  );

  Widget _dots(Look look) => ExcludeSemantics(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        for (var i = 0; i < widget.items.length; i++)
          AnimatedContainer(
            duration: Motion.medium,
            curve: Motion.curve,
            width: i == _index ? 18 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: i == _index ? look.accent : Colors.white30,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
    ),
  );

  /// Material: uma capa grande e as próximas espremidas na borda.
  Widget _material(BuildContext context, Look look) {
    final screen = MediaQuery.sizeOf(context);
    final height = math.min(screen.width * 0.82, screen.height * 0.38).clamp(220.0, 420.0).roundToDouble();
    // A capa grande ocupa 6 das 9 partes da faixa.
    final cover = (screen.width - 24) * 6 / 9;
    return Padding(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 84, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: CarouselView.weighted(
                flexWeights: const [6, 2, 1],
                itemSnapping: true,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                backgroundColor: look.card,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                onTap: (i) => _open(widget.items[i]),
                onIndexChanged: _moved,
                children: [
                  for (final item in widget.items)
                    // Largura fixa: a capa é cortada ao espremer, não redimensionada.
                    OverflowBox(
                      minWidth: cover,
                      maxWidth: cover,
                      child: Semantics(label: item.name, button: true, child: _cover(item)),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _title(look, 36),
                const SizedBox(height: 4),
                _facts(look),
                const SizedBox(height: 14),
                _play(look, 60),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// HyperOS: a capa na tela toda e um painel de vidro por cima do fim dela.
  Widget _hyper(BuildContext context, Look look) {
    final screen = MediaQuery.sizeOf(context);
    final height = math.min(screen.width * 1.5, screen.height * 0.68).roundToDouble();
    return Column(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            // A capa some aos poucos no fundo borrado.
            ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black, Colors.black, Colors.transparent],
                stops: [0, 0.7, 1],
              ).createShader(rect),
              child: SizedBox(
                height: height,
                child: PageView.builder(
                  controller: _pages,
                  itemCount: widget.items.length,
                  onPageChanged: _moved,
                  itemBuilder: (context, i) => Semantics(
                    label: widget.items[i].name,
                    button: true,
                    child: GestureDetector(
                      onTap: () => _open(widget.items[i]),
                      child: _cover(widget.items[i]),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, height - 150, 16, 0),
              child: LookCard(
                radius: 32,
                // Tem texto por cima: cobre um pouco mais que o menu.
                color: look.background.withValues(alpha: 0.48),
                blur: true,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _title(look, 28),
                      const SizedBox(height: 4),
                      Row(
                        spacing: 12,
                        children: [
                          Expanded(child: _facts(look)),
                          _dots(look),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _play(look, 52),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  /// Nothing: um quadro grande e o botão vermelho redondo ao lado do título.
  Widget _nothing(BuildContext context, Look look) {
    final screen = MediaQuery.sizeOf(context);
    final side = math.min(screen.width - 32, screen.height * 0.44).roundToDouble();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 84, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: SizedBox(
              height: side,
              child: PageView.builder(
                controller: _pages,
                itemCount: widget.items.length,
                onPageChanged: _moved,
                itemBuilder: (context, i) => Semantics(
                  label: widget.items[i].name,
                  button: true,
                  child: GestureDetector(onTap: () => _open(widget.items[i]), child: _cover(widget.items[i])),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            spacing: 16,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _title(look, 32),
                    const SizedBox(height: 4),
                    _facts(look),
                    const SizedBox(height: 10),
                    _dots(look),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Assistir',
                style: IconButton.styleFrom(
                  backgroundColor: look.play,
                  foregroundColor: look.onPlay,
                  fixedSize: const Size.square(64),
                ),
                onPressed: () => _open(_item),
                icon: const Icon(Icons.play_arrow_rounded, size: 32),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
