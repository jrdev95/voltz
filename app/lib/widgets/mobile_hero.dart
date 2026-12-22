import 'package:material_ui/material_ui.dart';

import '../src/rust/api/catalog.dart';
import 'catalog_row_view.dart';
import 'common.dart';
import 'side_nav.dart' show accent;

/// Destaques da tela inicial no celular em pé: capas grandes para deslizar com
/// o dedo, com a vizinha aparecendo na borda. Atrás, o fundo do título atual.
class MobileHero extends StatefulWidget {
  const MobileHero({super.key, required this.items});

  final List<MetaItem> items;

  /// Tamanho da capa: quase a largura da tela, sem tomar a altura toda.
  static Size cardSize(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final height = ((screen.width - 96) * 1.5).clamp(0.0, screen.height * 0.48).roundToDouble();
    return Size(height / 1.5, height);
  }

  @override
  State<MobileHero> createState() => _MobileHeroState();
}

class _MobileHeroState extends State<MobileHero> {
  PageController? _pages;
  late int _page = widget.items.length * 100; // dá para deslizar para os dois lados

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final fraction = (MobileHero.cardSize(context).width + 16) / MediaQuery.sizeOf(context).width;
    if (_pages?.viewportFraction == fraction) return;
    final old = _pages;
    _pages = PageController(viewportFraction: fraction, initialPage: _page);
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  void _open(MetaItem item) => openDetail(context, item, 'destaque/${item.kind}/${item.id}');

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final card = MobileHero.cardSize(context);
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final pages = _pages!;
    final index = _page % items.length;
    return Stack(
      children: [
        // Acaba antes do degradê: senão sobra uma linha fina da imagem no fim.
        Positioned.fill(
          bottom: 4,
          child: AnimatedSwitcher(
            duration: Motion.slow,
            child: Opacity(
              key: ValueKey(items[index].id),
              opacity: 0.35,
              child: SizedBox.expand(
                child: NetImage(url: items[index].background, icon: Icons.image),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [bg.withValues(alpha: 0.4), bg.withValues(alpha: 0.55), bg],
                stops: const [0, 0.5, 0.96],
              ),
            ),
          ),
        ),
        Padding(
          // Deixa livre a faixa da busca.
          padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 88),
          child: Column(
            children: [
              SizedBox(
                height: card.height,
                child: PageView.builder(
                  controller: pages,
                  onPageChanged: (p) => setState(() => _page = p),
                  itemBuilder: (context, i) => AnimatedBuilder(
                    animation: pages,
                    builder: (context, child) {
                      final at = pages.hasClients && pages.position.haveDimensions
                          ? pages.page!
                          : _page.toDouble();
                      final away = (at - i).abs().clamp(0.0, 1.0);
                      return Transform.scale(scale: 1 - 0.08 * away, child: child);
                    },
                    child: _HeroCard(
                      item: items[i % items.length],
                      onTap: () => _open(items[i % items.length]),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AnimatedSwitcher(
                duration: Motion.fast,
                child: Text(
                  _facts(items[index]),
                  key: ValueKey(items[index].id),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  fixedSize: Size(card.width, 48),
                  textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                onPressed: () => _open(items[index]),
                icon: const Icon(Icons.play_arrow_rounded, size: 24),
                label: const Text('Assistir'),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < items.length; i++)
                    AnimatedContainer(
                      duration: Motion.medium,
                      curve: Motion.curve,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == index ? 20 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: i == index ? Colors.white : Colors.white24,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ],
    );
  }
}

/// Só o cartaz: o nome do filme costuma vir embaixo, então nada por cima dele.
class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.item, required this.onTap});

  final MetaItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Semantics(
        label: item.name,
        button: true,
        child: GestureDetector(
          onTap: onTap,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: NetImage(url: item.poster ?? item.background),
          ),
        ),
      ),
    );
  }
}

/// "Filme · 2026 · ★ 8,1".
String _facts(MetaItem item) {
  final rating = item.imdbRating;
  return [
    kindLabel(item.kind),
    if (item.releaseInfo?.isNotEmpty ?? false) item.releaseInfo!,
    if (rating != null && rating != 'N/A') '★ ${rating.replaceAll('.', ',')}',
  ].join('  ·  ');
}

/// O mesmo espaço enquanto os destaques carregam.
class MobileHeroSkeleton extends StatelessWidget {
  const MobileHeroSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final card = MobileHero.cardSize(context);
    return Padding(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 88, bottom: 124),
      child: Center(
        child: Skeleton(width: card.width, height: card.height, radius: 24),
      ),
    );
  }
}
