import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../pages/detail_page.dart';
import '../src/rust/api/catalog.dart';
import '../util/app_error.dart';
import '../util/device.dart';
import '../util/look.dart';
import 'common.dart';
import 'pressable.dart';
import 'smooth_scroll.dart';
import 'tv_shelf.dart';
import 'poster_image.dart';

// Título (duas linhas; no celular em pé, uma) + folga do zoom.
double _belowPoster(BuildContext context) => isCompact(context) ? 44 : 64;
double _gap(BuildContext context) => isCompact(context) ? 12 : 18;
double _endInset(BuildContext context) => isCompact(context) ? 16 : 40;

/// Abre a página do título a partir de um item de catálogo.
void openDetail(BuildContext context, MetaItem item, String heroTag) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => DetailPage(
        kind: item.kind,
        id: item.id,
        name: item.name,
        poster: item.poster,
        preview: item,
        heroTag: heroTag,
      ),
    ),
  );
}

/// Uma fileira horizontal de capas (um catálogo de um addon), com setas
/// para rolar no desktop (a roda do mouse só rola na vertical).
class CatalogRowView extends StatefulWidget {
  const CatalogRowView({super.key, required this.row});

  final CatalogRow row;

  @override
  State<CatalogRowView> createState() => _CatalogRowViewState();
}

class _CatalogRowViewState extends State<CatalogRowView> {
  final _scroll = SmoothScrollController();
  final _first = FocusNode();
  bool _hover = false;

  @override
  void dispose() {
    _scroll.dispose();
    _first.dispose();
    super.dispose();
  }

  void _page(int direction) {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    final target = (pos.pixels + direction * pos.viewportDimension * 0.8).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    _scroll.animateTo(target, duration: Motion.slow, curve: Motion.curve);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final row = widget.row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            RowInset.of(context),
            24,
            _endInset(context),
            isCompact(context) ? 4 : 10,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  row.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (isCompact(context) ? theme.textTheme.titleMedium : theme.textTheme.titleLarge)
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        if (row.error != null)
          Padding(
            padding: EdgeInsets.fromLTRB(RowInset.of(context), 0, 40, 0),
            child: Text(AppError.from(row.error!).line, style: TextStyle(color: theme.colorScheme.error)),
          )
        else if (row.items.isEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(RowInset.of(context), 0, 40, 0),
            child: const Text('Catálogo vazio'),
          )
        else
          MouseRegion(
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: SizedBox(
              height: posterHeightOf(context) + _belowPoster(context),
              child: TvShelf(
                scroll: _scroll,
                first: _first,
                child: Stack(
                  children: [
                    ListView.separated(
                      controller: _scroll,
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      padding: EdgeInsets.fromLTRB(RowInset.of(context), 8, _endInset(context), 0),
                      itemCount: row.items.length,
                      separatorBuilder: (_, _) => SizedBox(width: _gap(context)),
                      itemBuilder: (context, i) {
                        final item = row.items[i];
                        return PosterCard(
                          item: item,
                          focusNode: i == 0 ? _first : null,
                          heroTag: '${row.addonId}/${row.kind}/${row.catalogId}/$i/${item.id}',
                        );
                      },
                    ),
                    _Arrow(visible: _hover, left: true, onPressed: () => _page(-1)),
                    _Arrow(visible: _hover, left: false, onPressed: () => _page(1)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({required this.visible, required this.left, required this.onPressed});

  final bool visible;
  final bool left;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      // Na tela inicial a fileira passa por baixo da barra lateral: a seta fica à direita dela.
      left: left ? (RowInset.of(context) - 52).clamp(12.0, double.infinity) : null,
      right: left ? null : 12,
      top: posterHeightOf(context) / 2 - 16,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: Motion.fast,
          // Só para o mouse: teclado e controle já andam capa a capa.
          child: ExcludeFocus(
            child: IconButton.filledTonal(
              onPressed: onPressed,
              icon: Icon(left ? Icons.chevron_left : Icons.chevron_right),
            ),
          ),
        ),
      ),
    );
  }
}

/// Capa clicável: cresce um pouco ao passar o mouse, e "voa" até a
/// página do título (Hero) ao clicar.
class PosterCard extends StatefulWidget {
  const PosterCard({super.key, required this.item, required this.heroTag, this.focusNode});

  final MetaItem item;
  final String heroTag;
  final FocusNode? focusNode;

  @override
  State<PosterCard> createState() => _PosterCardState();
}

class _PosterCardState extends State<PosterCard> {
  bool _hover = false;
  Timer? _prefetch;

  void _setHover(bool hover) {
    setState(() => _hover = hover);
    _prefetch?.cancel();
    // Mouse parado na capa: já começa a buscar a página do título.
    if (hover) {
      _prefetch = Timer(Duration(milliseconds: Device.isTv ? 700 : 250), () {
        prefetchMeta(kind: widget.item.kind, id: widget.item.id);
      });
    }
  }

  @override
  void dispose() {
    _prefetch?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final theme = Theme.of(context);
    final height = posterHeightOf(context);
    // Proporção da capa conforme o addon declara (padrão: pôster vertical 2:3).
    final double width = switch (item.posterShape) {
      'landscape' => height * 16 / 9,
      'square' => height,
      _ => height * 2 / 3,
    };
    final poster = PosterImage(url: item.poster, radius: _coverRadius(context));
    return Pressable(
      focusNode: widget.focusNode,
      onHighlight: _setHover,
      onTap: () => openDetail(context, item, widget.heroTag),
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedScale(
              scale: _hover ? (Device.isAndroid ? 1.06 : 1.03) : 1,
              duration: Motion.fast,
              curve: Motion.curve,
              child: AnimatedContainer(
                duration: Motion.fast,
                height: height,
                width: width,
                foregroundDecoration: tvRing(_hover, _coverRadius(context)),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(_coverRadius(context))),
                child: Device.isTv ? poster : Hero(tag: widget.heroTag, child: poster),
              ),
            ),
            const SizedBox(height: 10),
            AnimatedDefaultTextStyle(
              // Animar o texto refaz a medida dele a cada quadro.
              duration: Duration.zero,
              style:
                  ((isCompact(context) ? theme.textTheme.bodySmall : theme.textTheme.bodyMedium) ??
                          const TextStyle())
                      .copyWith(
                        color: _hover ? theme.colorScheme.onSurface : theme.colorScheme.onSurfaceVariant,
                        fontWeight: _hover ? FontWeight.w600 : FontWeight.w400,
                      ),
              child: Text(item.name, maxLines: isCompact(context) ? 1 : 2, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fileira de placeholders enquanto os catálogos carregam. Com `title`,
/// mostra o nome real da fileira em vez de uma barra.
class SkeletonRow extends StatelessWidget {
  const SkeletonRow({super.key, this.title});

  final String? title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(RowInset.of(context), 24, 40, 12),
          child: title == null
              ? const Skeleton(width: 220, height: 22, radius: 6)
              : Text(
                  title!,
                  style: (isCompact(context) ? theme.textTheme.titleMedium : theme.textTheme.titleLarge)
                      ?.copyWith(fontWeight: FontWeight.w700, color: theme.colorScheme.onSurfaceVariant),
                ),
        ),
        SizedBox(
          height: posterHeightOf(context) + _belowPoster(context),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(RowInset.of(context), 0, 40, 0),
            itemCount: 10,
            separatorBuilder: (_, _) => SizedBox(width: _gap(context)),
            itemBuilder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Skeleton(
                  width: posterHeightOf(context) * 2 / 3,
                  height: posterHeightOf(context),
                  radius: _coverRadius(context),
                ),
                const SizedBox(height: 10),
                const Skeleton(width: 100, height: 14, radius: 4),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Carrega uma fileira sozinha e mostra: placeholders → capas, ou o erro com
/// "Tentar de novo". Fileira vazia some, para não poluir a tela.
class CatalogRowLoader extends StatefulWidget {
  const CatalogRowLoader({super.key, required this.catalog, required this.refreshToken, this.onLoaded});

  final CatalogRef catalog;

  /// Muda quando o usuário pede para recarregar tudo (ignora o cache).
  final int refreshToken;

  /// Avisado quando a fileira chega (a tela inicial usa para o banner).
  final ValueChanged<CatalogRow>? onLoaded;

  @override
  State<CatalogRowLoader> createState() => _CatalogRowLoaderState();
}

class _CatalogRowLoaderState extends State<CatalogRowLoader> {
  CatalogRow? _row;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(refresh: false);
  }

  @override
  void didUpdateWidget(CatalogRowLoader old) {
    super.didUpdateWidget(old);
    if (old.refreshToken != widget.refreshToken) _load(refresh: true);
  }

  Future<void> _load({required bool refresh}) async {
    setState(() {
      _row = null;
      _error = null;
    });
    final c = widget.catalog;
    try {
      final row = await catalogRow(
        addonId: c.addonId,
        kind: c.kind,
        catalogId: c.catalogId,
        refresh: refresh,
      );
      if (!mounted) return;
      setState(() => _row = row);
      widget.onLoaded?.call(row);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = _row;
    Widget child;
    if (_error != null || row?.error != null) {
      child = _RowError(
        title: widget.catalog.title,
        message: AppError.from(_error ?? row!.error!).line,
        onRetry: () => _load(refresh: true),
      );
    } else if (row == null) {
      child = SkeletonRow(title: widget.catalog.title);
    } else if (row.items.isEmpty) {
      child = const SizedBox.shrink();
    } else {
      child = CatalogRowView(row: row);
    }
    return AnimatedSwitcher(
      duration: Motion.medium,
      switchInCurve: Motion.curve,
      child: KeyedSubtree(
        key: ValueKey(row == null ? (_error == null ? 'loading' : 'error') : 'row'),
        child: child,
      ),
    );
  }
}

class _RowError extends StatelessWidget {
  const _RowError({required this.title, required this.message, required this.onRetry});

  final String title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(RowInset.of(context), 20, 40, 4),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.colorScheme.errorContainer.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(Icons.cloud_off_rounded, color: theme.colorScheme.error),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Tentar de novo'),
            ),
          ],
        ),
      ),
    );
  }
}

double _coverRadius(BuildContext context) => corner(Look.of(context).cover);
