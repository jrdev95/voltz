part of 'detail_page.dart';

/// Página do título no celular em pé: tudo rola numa página só, e o botão
/// principal fica fixo embaixo, ao alcance do polegar. As fontes sobem num
/// painel ([_DetailPageState._openSourcesSheet]).
class _MobileDetail extends StatelessWidget {
  const _MobileDetail(this.page);

  final _DetailPageState page;

  static const _gutter = 16.0;

  @override
  Widget build(BuildContext context) {
    final meta = page._meta;
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: Stack(
        children: [
          CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: _header(context)),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(_gutter, 16, _gutter, 0),
                sliver: SliverToBoxAdapter(child: _about(context)),
              ),
              if (meta != null && meta.videos.isNotEmpty) ..._episodes(context, meta),
              const SliverToBoxAdapter(child: SizedBox(height: 32)),
            ],
          ),
          Positioned(
            top: top + 8,
            left: 8,
            child: IconButton(
              tooltip: 'Voltar',
              style: IconButton.styleFrom(
                backgroundColor: const Color(0x99141414),
                foregroundColor: Colors.white,
                minimumSize: const Size.square(48),
              ),
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          ),
        ],
      ),
      // O histórico muda ao voltar do player: "Assistir" vira "Continuar".
      bottomNavigationBar: ListenableBuilder(
        listenable: WatchHistory.instance,
        builder: (context, _) => _MobileActions(page),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final meta = page._meta;
    final logo = meta?.logo;
    final screen = MediaQuery.sizeOf(context);
    final title = Text(
      meta?.name ?? page.widget.name,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800, height: 1.1),
    );
    return SizedBox(
      height: MediaQuery.paddingOf(context).top + (screen.height * 0.4).clamp(260.0, 380.0),
      child: Stack(
        fit: StackFit.expand,
        children: [
          NetImage(url: meta?.background ?? page.widget.preview?.background, icon: Icons.image),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [bg.withValues(alpha: 0.5), bg.withValues(alpha: 0), bg.withValues(alpha: 0.6), bg],
                stops: const [0, 0.3, 0.72, 1],
              ),
            ),
          ),
          Positioned(
            left: _gutter,
            right: _gutter,
            bottom: 0,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: logo == null ? 480 : 256,
                  maxHeight: logo == null ? 112 : 88,
                ),
                child: logo == null
                    ? title
                    : Image.network(
                        logo,
                        fit: BoxFit.contain,
                        alignment: Alignment.bottomLeft,
                        semanticLabel: page.widget.name,
                        errorBuilder: (_, _, _) => title,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _about(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final meta = page._meta;
    final preview = page.widget.preview;
    final rating = meta?.imdbRating ?? preview?.imdbRating;
    final release = meta?.releaseInfo ?? preview?.releaseInfo;
    final description = meta?.description ?? preview?.description;
    const fact = TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600);
    final muted = TextStyle(color: colors.onSurfaceVariant, fontSize: 13, height: 1.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            if (rating != null && rating != 'N/A')
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.star_rounded, size: 16, color: Color(0xFFF5C518)),
                  const SizedBox(width: 4),
                  Text(rating.replaceAll('.', ','), style: fact),
                ],
              ),
            if (release != null && release.isNotEmpty) Text(release, style: fact),
            if (meta?.runtime != null) Text(meta!.runtime!, style: fact),
          ],
        ),
        if (meta != null && meta.genres.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(meta.genres.take(3).join('  ·  '), style: muted),
        ],
        if (description != null && description.isNotEmpty) ...[
          const SizedBox(height: 16),
          _ReadMore(description),
        ],
        if (meta != null && meta.cast.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Com ${meta.cast.take(4).join(', ')}', style: muted),
        ],
        if (page._metaError != null) ...[const SizedBox(height: 16), FailureCard(error: page._metaError!)],
        if (meta?.trailerYtId != null) ...[
          const SizedBox(height: 16),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 48),
              side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
            ),
            onPressed: () => page._openTrailer(meta!.trailerYtId!),
            icon: const Icon(Icons.movie_creation_outlined, size: 20),
            label: const Text('Ver trailer'),
          ),
        ],
      ],
    );
  }

  List<Widget> _episodes(BuildContext context, api.MetaDetail meta) {
    final seasons = _DetailPageState._seasonsOf(meta);
    final episodes = meta.videos.where((v) => (v.season ?? 0) == page._season).toList();
    WatchEntry? watched;
    for (final e in WatchHistory.instance.entries) {
      if (e.target.metaId == meta.id) watched = e;
    }
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 32),
          child: SizedBox(
            height: 48,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: _gutter),
              itemCount: seasons.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final s = seasons[i];
                final on = s == page._season;
                return ChoiceChip(
                  selected: on,
                  onSelected: (_) => page._selectSeason(s),
                  showCheckmark: false,
                  label: Text(s == 0 ? 'Especiais' : 'Temporada $s'),
                  labelStyle: TextStyle(
                    color: on ? Theme.of(context).colorScheme.onPrimary : Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  selectedColor: Theme.of(context).colorScheme.primary,
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                );
              },
            ),
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.only(top: 8),
        sliver: SliverList.builder(
          itemCount: episodes.length,
          itemBuilder: (context, i) => _MobileEpisode(
            episode: episodes[i],
            progress: watched?.target.videoId == episodes[i].id && !watched!.upNext ? watched.progress : null,
            onTap: () => page._openEpisode(episodes[i]),
            onMenu: (card, at) => page._episodeMenu(episodes[i], card, at),
          ),
        ),
      ),
    ];
  }
}

/// Barra fixa: o botão principal e, em filmes, a lista de fontes.
class _MobileActions extends StatelessWidget {
  const _MobileActions(this.page);

  final _DetailPageState page;

  @override
  Widget build(BuildContext context) {
    final go = _MainAction.of(page);
    final series = page._isSeries;
    final streams = page._streams?.fold<int>(0, (n, g) => n + g.streams.length) ?? 0;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Look.of(context).bar,
        border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.06))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // O que o botão vai tocar, para não ser uma surpresa.
              if (!go.started && go.best != null) ...[
                Text(
                  _describeStream(page, go.best!),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white60, fontSize: 13),
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 52),
                        textStyle: appText(size: 15, weight: FontWeight.w700),
                      ),
                      onPressed: go.busy ? null : go.onPressed,
                      icon: go.busy
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70),
                            )
                          : const Icon(Icons.play_arrow_rounded, size: 26),
                      label: Text(go.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                  if (!series && page._meta != null) ...[
                    const SizedBox(width: 12),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.1),
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 52),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        textStyle: appText(size: 15, weight: FontWeight.w600),
                      ),
                      onPressed: page._openSourcesSheet,
                      icon: const Icon(Icons.layers_outlined, size: 20),
                      label: Text(streams > 0 ? 'Fontes ($streams)' : 'Fontes'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// O que o botão principal faz agora: continuar, assistir ou esperar as fontes.
class _MainAction {
  const _MainAction({
    required this.label,
    required this.busy,
    required this.started,
    required this.best,
    required this.onPressed,
  });

  factory _MainAction.of(_DetailPageState page) {
    final id = page._meta?.id ?? page.widget.id;
    WatchEntry? started;
    for (final e in WatchHistory.instance.entries) {
      if (e.target.metaId == id) started = e;
    }
    final series = page._isSeries;
    final best = series ? null : page._bestStream;
    final busy =
        started == null && (page._meta == null && page._metaError == null || !series && page._loadingStreams);
    final onPressed = started != null
        ? () => page._resume(started!)
        : page._meta == null && !page._loadingStreams && best == null
        ? null
        : page._primaryAction;
    return _MainAction(
      busy: busy,
      started: started != null,
      best: best,
      onPressed: onPressed,
      label: started != null
          ? started.resumeLabel
          : busy
          ? 'Procurando fontes…'
          : onPressed == null
          ? 'Sem fontes disponíveis'
          : page._primaryLabel,
    );
  }

  final String label;
  final bool busy;
  final bool started;
  final api.StreamItem? best;
  final VoidCallback? onPressed;
}

/// "Torrentio 1080p · áudio em português · excelente".
String _describeStream(_DetailPageState page, api.StreamItem s) {
  final rank = page._rankOf(s);
  return [
    (s.name ?? (s.isTorrent ? 'Torrent' : 'Link')).replaceAll(RegExp(r'\s+'), ' ').trim(),
    if (ptAudioOfStream(s) == PtAudio.yes) 'áudio em português',
    if (rank != null) rank.verdict,
  ].join(' · ');
}

/// Sinopse em 3 linhas; um toque mostra o resto.
class _ReadMore extends StatefulWidget {
  const _ReadMore(this.text);

  final String text;

  @override
  State<_ReadMore> createState() => _ReadMoreState();
}

class _ReadMoreState extends State<_ReadMore> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 15, height: 1.5);
    return LayoutBuilder(
      builder: (context, box) {
        final measure = TextPainter(
          text: TextSpan(text: widget.text, style: DefaultTextStyle.of(context).style.merge(style)),
          maxLines: 3,
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: box.maxWidth);
        final long = measure.didExceedMaxLines;
        measure.dispose();
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: long ? () => setState(() => _open = !_open) : null,
          child: AnimatedSize(
            duration: Motion.medium,
            curve: Motion.curve,
            alignment: Alignment.topLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.text,
                  maxLines: _open ? null : 3,
                  overflow: _open ? null : TextOverflow.ellipsis,
                  style: style,
                ),
                if (long)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      _open ? 'Mostrar menos' : 'Ler mais',
                      style: TextStyle(
                        color: Look.of(context).link,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MobileEpisode extends StatelessWidget {
  const _MobileEpisode({
    required this.episode,
    required this.progress,
    required this.onTap,
    required this.onMenu,
  });

  final api.Episode episode;

  /// Quanto já foi visto (`null` = não é o episódio em andamento).
  final double? progress;
  final VoidCallback onTap;
  final _EpisodeMenu onMenu;

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13, height: 1.4);
    final ep = episode;
    return InkWell(
      onTap: onTap,
      onLongPress: () => onMenu(context, null),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 128,
                    height: 72,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        NetImage(url: ep.thumbnail, icon: Icons.tv_rounded),
                        if (progress != null)
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 4,
                              color: Look.of(context).accent,
                              backgroundColor: Colors.black54,
                            ),
                          ),
                        WatchedBadge(ep.id),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${ep.episode ?? '?'}. ${ep.title ?? 'Episódio ${ep.episode ?? ''}'}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                      if (ep.released != null) ...[
                        const SizedBox(height: 4),
                        Text(formatDatePt(ep.released!), style: muted),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(Icons.play_circle_outline_rounded, color: Colors.white70, size: 28),
              ],
            ),
            if (ep.overview?.isNotEmpty ?? false) ...[
              const SizedBox(height: 8),
              Text(ep.overview!, maxLines: 2, overflow: TextOverflow.ellipsis, style: muted),
            ],
          ],
        ),
      ),
    );
  }
}
