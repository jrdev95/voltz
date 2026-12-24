part of 'detail_page.dart';

/// Página do título no computador: o fundo aparece inteiro, os episódios ficam
/// numa fileira embaixo e as fontes abrem num painel que entra pela direita.
class _DesktopDetail extends StatelessWidget {
  const _DesktopDetail(this.page);

  final _DetailPageState page;

  static const _gutter = 56.0;

  @override
  Widget build(BuildContext context) {
    final meta = page._meta;
    final series = page._isSeries;
    final open = page._episode != null || page._drawer;
    final top = MediaQuery.paddingOf(context).top;
    return PopScope(
      // O Voltar do Android fecha primeiro o painel das fontes.
      canPop: !(Device.isAndroid && open),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) page._closeDrawer();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              open ? page._closeDrawer() : Navigator.of(context).maybePop(),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            body: LayoutBuilder(
              builder: (context, c) {
                // Filme: o fundo ocupa a janela. Série: sobra lugar para os episódios.
                final hero = series ? (c.maxHeight * 0.62).clamp(420.0, 720.0) : c.maxHeight;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    _SmoothPage(
                      child: Stack(
                        children: [
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 0,
                            height: hero,
                            child: _DesktopBackdrop(url: meta?.background ?? page.widget.preview?.background),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                constraints: BoxConstraints(minHeight: hero),
                                alignment: Alignment.centerLeft,
                                padding: EdgeInsets.fromLTRB(_gutter, 88 + top, _gutter, 32),
                                // O histórico muda ao voltar do vídeo: "Assistir" vira "Continuar".
                                child: ListenableBuilder(
                                  listenable: WatchHistory.instance,
                                  builder: (context, _) => _info(context),
                                ),
                              ),
                              if (series) _episodes(context, meta!),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      top: 20 + top,
                      left: 20,
                      child: IconButton(
                        tooltip: 'Voltar (Esc)',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                    ),
                    _Drawer(
                      open: open,
                      width: math.min(480, c.maxWidth * 0.92),
                      onClose: page._closeDrawer,
                      builder: _sources,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _info(BuildContext context) {
    final meta = page._meta;
    final preview = page.widget.preview;
    final name = meta?.name ?? page.widget.name;
    final rating = meta?.imdbRating ?? preview?.imdbRating;
    final release = meta?.releaseInfo ?? preview?.releaseInfo;
    final description = meta?.description ?? preview?.description;
    final started = page._started;
    final series = page._isSeries;
    final trailer = meta?.trailerYtId;
    final loading = meta == null && page._metaError == null;
    final title = Text(
      name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 54, fontWeight: FontWeight.w900, height: 1.05, letterSpacing: -0.5),
    );
    const fact = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 600),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440, maxHeight: 130),
            child: meta?.logo == null
                ? title
                : Image.network(
                    meta!.logo!,
                    fit: BoxFit.contain,
                    alignment: Alignment.centerLeft,
                    semanticLabel: name,
                    errorBuilder: (_, _, _) => title,
                  ),
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 22,
            runSpacing: 6,
            children: [
              if (release != null && release.isNotEmpty) Text(release, style: fact),
              if (meta?.runtime != null) Text(meta!.runtime!, style: fact),
              if (rating != null && rating != 'N/A')
                Text('${rating.replaceAll('.', ',')} no IMDb', style: fact),
              if (meta != null && meta.genres.isNotEmpty)
                Text(meta.genres.take(3).join(', '), style: fact.copyWith(color: Colors.white60)),
            ],
          ),
          if (description != null) ...[
            const SizedBox(height: 16),
            Text(
              description,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15.5, height: 1.55, color: Color(0xD9FFFFFF)),
            ),
          ],
          if (meta != null && meta.cast.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Com ${meta.cast.take(4).join(', ')}',
              style: const TextStyle(fontSize: 14, color: Colors.white60),
            ),
          ],
          if (page._metaError != null) ...[
            const SizedBox(height: 16),
            Text(
              'Falha ao carregar: ${AppError.from(page._metaError!).line}',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 28),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  textStyle: appText(size: 15, weight: FontWeight.w700),
                ),
                onPressed: started != null
                    ? () => page._resume(started)
                    : loading
                    ? null
                    : series
                    ? page._primaryAction
                    : page._openDrawer,
                icon: const Icon(Icons.play_arrow_rounded, size: 24),
                label: Text(started == null ? page._primaryLabel : started.resumeLabel),
              ),
              if (started != null && !series && meta != null)
                _PlainButton(label: 'Outras fontes', onPressed: page._openDrawer),
              if (trailer != null)
                _PlainButton(label: 'Trailer', onPressed: () => page._openTrailer(trailer)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _episodes(BuildContext context, api.MetaDetail meta) {
    final seasons = _DetailPageState._seasonsOf(meta);
    final season = page._season ?? seasons.first;
    String nameOf(int s) => s == 0 ? 'Especiais' : 'Temporada $s';
    final all = meta.videos.where((v) => (v.season ?? 0) == season).toList();
    final q = page._episodeQuery.trim().toLowerCase();
    final shown = q.isEmpty
        ? all
        : all.where((v) => (v.title ?? '').toLowerCase().contains(q) || '${v.episode}' == q).toList();
    return _EpisodeShelf(
      key: ValueKey(season),
      episodes: shown,
      started: page._started,
      onOpen: page._openEpisode,
      onMenu: page._episodeMenu,
      leading: [
        const Text('Episódios', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(width: 18),
        if (seasons.length > 1)
          PopupMenuButton<int>(
            tooltip: '',
            position: PopupMenuPosition.under,
            initialValue: season,
            onSelected: page._selectSeason,
            itemBuilder: (_) => [
              for (final s in seasons) PopupMenuItem(value: s, height: 40, child: Text(nameOf(s))),
            ],
            child: DeskValueBox(label: nameOf(season), icon: Icons.expand_more_rounded),
          )
        else
          Text(nameOf(season), style: const TextStyle(fontSize: 14, color: Colors.white60)),
      ],
      // Só quando há muitos: numa temporada comum, passar o olho é mais rápido.
      search: all.length <= 15
          ? null
          : SizedBox(
              width: 220,
              child: _EpisodeSearch(initial: page._episodeQuery, onChanged: page._setEpisodeQuery),
            ),
    );
  }

  /// O painel das fontes, de um episódio ou do filme.
  Widget _sources(BuildContext context) {
    final ep = page._episode;
    final meta = page._meta;
    final overview = ep?.overview;
    final groups = page._streams;
    final loading =
        page._loadingStreams || groups == null && page._streamsError == null && page._metaError == null;
    final best = page._bestStream;
    void play(api.StreamItem s) {
      page._play(s);
      page._closeDrawer();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(28, 20 + MediaQuery.paddingOf(context).top, 16, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      ep == null
                          ? (meta?.releaseInfo ?? '')
                          : [
                              'T${ep.season ?? 0}E${ep.episode ?? 0}',
                              if (ep.released != null) formatDatePt(ep.released!),
                            ].join(', '),
                      style: const TextStyle(fontSize: 13, color: Colors.white60),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Fechar (Esc)',
                    onPressed: page._closeDrawer,
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(
                  ep == null ? (meta?.name ?? page.widget.name) : ep.title ?? 'Episódio ${ep.episode ?? ''}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, height: 1.25),
                ),
              ),
              if (overview != null) ...[
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(
                    overview,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, height: 1.5, color: Colors.white70),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                ),
                onPressed: best == null ? null : () => play(best),
                icon: const Icon(Icons.play_arrow_rounded, size: 22),
                label: Text(loading ? 'Procurando fontes…' : 'Assistir a melhor'),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: Colors.white10),
        if (groups != null && groups.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 14, 20, 10),
            child: Row(
              spacing: 8,
              children: [
                const Text('Fontes', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                if (page._ranking)
                  const Tooltip(
                    message: 'Conferindo os seeders nos trackers',
                    child: SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white54),
                    ),
                  ),
                const Spacer(),
                _Toggle(
                  label: 'PT-BR primeiro',
                  on: page._preferPt,
                  onTap: () => page._setPreferPt(!page._preferPt),
                ),
                _filter(groups),
              ],
            ),
          ),
        Expanded(child: _list(loading, groups, play)),
      ],
    );
  }

  Widget _filter(List<api.StreamGroup> groups) {
    final chosen = groups.where((g) => g.addonId == page._addonFilter).firstOrNull;
    return PopupMenuButton<String>(
      tooltip: '',
      position: PopupMenuPosition.under,
      onSelected: (v) => v == '/ordem' ? page._toggleSort() : page._setAddonFilter(v.isEmpty ? null : v),
      itemBuilder: (_) => [
        CheckedPopupMenuItem(
          value: '',
          height: 40,
          checked: chosen == null,
          child: const Text('Todos os addons'),
        ),
        for (final g in groups)
          CheckedPopupMenuItem(
            value: g.addonId,
            height: 40,
            checked: g.addonId == page._addonFilter,
            child: Text('${g.addonName} (${g.streams.length})'),
          ),
        const PopupMenuDivider(),
        CheckedPopupMenuItem(
          value: '/ordem',
          height: 40,
          checked: page._sortBest,
          child: const Text('Melhores no topo'),
        ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 170),
        child: _Box(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  chosen?.addonName ?? 'Todos os addons',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              const Icon(Icons.expand_more_rounded, size: 18, color: Colors.white70),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list(bool loading, List<api.StreamGroup>? groups, ValueChanged<api.StreamItem> play) {
    const padding = EdgeInsets.fromLTRB(28, 16, 28, 16);
    final error = page._streamsError ?? (groups == null ? page._metaError : null);
    if (error != null) {
      return SingleChildScrollView(
        padding: padding,
        child: FailureCard(error: error),
      );
    }
    if (loading) {
      return ListView(
        padding: padding,
        children: const [
          Skeleton(height: 64),
          SizedBox(height: 10),
          Skeleton(height: 64),
          SizedBox(height: 10),
          Skeleton(height: 64),
        ],
      );
    }
    if (groups == null || groups.isEmpty) {
      return const EmptyState(
        icon: Icons.extension_off_rounded,
        message: 'Nenhum addon de vídeo instalado para este título.\nInstale um na aba Addons.',
      );
    }
    final chosen = groups.where((g) => page._addonFilter == null || g.addonId == page._addonFilter).toList();
    final rows = page._sortBest && (page._ranks != null || page._preferPt)
        ? page._bestOrder(chosen)
        : [
            for (final g in chosen)
              for (final s in g.streams) (g, s),
          ];
    final failed = chosen.where((g) => g.error != null).toList();
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        for (final (g, s) in rows)
          _SourceRow(
            stream: s,
            addon: groups.length > 1 ? g.addonName : null,
            rank: page._rankOf(s),
            ranking: page._ranking,
            onPlay: () => play(s),
          ),
        if (rows.isEmpty && failed.isEmpty)
          const Padding(
            padding: padding,
            child: Text('Nenhuma fonte encontrada.', style: TextStyle(color: Colors.white60)),
          ),
        for (final g in failed)
          Padding(
            padding: padding,
            child: Text(
              '${g.addonName}: ${AppError.from(g.error!).line}',
              style: const TextStyle(fontSize: 13, color: Color(0xFFFF8A80)),
            ),
          ),
      ],
    );
  }
}

/// Rolagem da página com a roda macia.
class _SmoothPage extends StatefulWidget {
  const _SmoothPage({required this.child});

  final Widget child;

  @override
  State<_SmoothPage> createState() => _SmoothPageState();
}

class _SmoothPageState extends State<_SmoothPage> {
  final _scroll = SmoothScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(controller: _scroll, child: widget.child);
}

class _DesktopBackdrop extends StatelessWidget {
  const _DesktopBackdrop({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Termina antes da borda: encostada nela, a imagem vazava numa linha fina.
        Positioned.fill(
          bottom: 8,
          child: NetImage(url: url, alignment: Alignment.topCenter, icon: Icons.image),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [bg.withValues(alpha: 0.96), bg.withValues(alpha: 0.8), bg.withValues(alpha: 0)],
              stops: const [0, 0.32, 0.72],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [bg.withValues(alpha: 0.4), bg.withValues(alpha: 0), bg.withValues(alpha: 0), bg, bg],
              stops: const [0, 0.2, 0.55, 0.97, 1],
            ),
          ),
        ),
      ],
    );
  }
}

/// Os episódios da temporada, deitados numa fileira. Abre já no que está em
/// andamento.
class _EpisodeShelf extends StatefulWidget {
  const _EpisodeShelf({
    super.key,
    required this.episodes,
    required this.started,
    required this.onOpen,
    required this.onMenu,
    required this.leading,
    required this.search,
  });

  final List<api.Episode> episodes;
  final WatchEntry? started;
  final ValueChanged<api.Episode> onOpen;
  final void Function(api.Episode episode, BuildContext card, Offset? at) onMenu;
  final List<Widget> leading;
  final Widget? search;

  static const _width = 284.0;
  static const _gap = 18.0;

  @override
  State<_EpisodeShelf> createState() => _EpisodeShelfState();
}

class _EpisodeShelfState extends State<_EpisodeShelf> {
  final _scroll = SmoothScrollController();

  @override
  void initState() {
    super.initState();
    final i = widget.episodes.indexWhere((e) => e.id == widget.started?.target.videoId);
    if (i <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final to = i * (_EpisodeShelf._width + _EpisodeShelf._gap);
      _scroll.jumpTo(to.clamp(0.0, _scroll.position.maxScrollExtent));
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _page(int direction) {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    final to = (p.pixels + direction * p.viewportDimension * 0.8).clamp(0.0, p.maxScrollExtent);
    _scroll.animateTo(to, duration: Motion.slow, curve: Motion.curve);
  }

  @override
  Widget build(BuildContext context) {
    const gutter = _DesktopDetail._gutter;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(gutter, 0, 40, 18),
          child: SizedBox(
            height: 40,
            child: Row(
              children: [
                ...widget.leading,
                const Spacer(),
                ?widget.search,
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Anteriores',
                  onPressed: () => _page(-1),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                IconButton(
                  tooltip: 'Próximos',
                  onPressed: () => _page(1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          height: _EpisodeShelf._width * 9 / 16 + 84,
          child: widget.episodes.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  child: Text('Nenhum episódio encontrado.', style: TextStyle(color: Colors.white60)),
                )
              : ListView.separated(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: gutter),
                  itemCount: widget.episodes.length,
                  separatorBuilder: (_, _) => const SizedBox(width: _EpisodeShelf._gap),
                  itemBuilder: (context, i) {
                    final ep = widget.episodes[i];
                    final s = widget.started;
                    return _EpisodeCard(
                      episode: ep,
                      started: s?.target.videoId == ep.id ? s : null,
                      onTap: () => widget.onOpen(ep),
                      onMenu: (card, at) => widget.onMenu(ep, card, at),
                    );
                  },
                ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _EpisodeCard extends StatefulWidget {
  const _EpisodeCard({
    required this.episode,
    required this.started,
    required this.onTap,
    required this.onMenu,
  });

  final api.Episode episode;
  final WatchEntry? started;
  final VoidCallback onTap;
  final _EpisodeMenu onMenu;

  @override
  State<_EpisodeCard> createState() => _EpisodeCardState();
}

class _EpisodeCardState extends State<_EpisodeCard> {
  bool _hover = false;

  String get _subtitle {
    final s = widget.started;
    if (s != null && s.durationMs > 0) {
      final left = Duration(milliseconds: math.max(0, s.durationMs - s.positionMs)).inMinutes;
      return 'Faltam ${math.max(1, left)} min';
    }
    final date = widget.episode.released;
    return date == null ? '' : formatDatePt(date);
  }

  @override
  Widget build(BuildContext context) {
    final ep = widget.episode;
    return GestureDetector(
      onSecondaryTapUp: (d) => widget.onMenu(context, d.globalPosition),
      child: Pressable(
        onHighlight: (v) => setState(() => _hover = v),
        onLongPress: () => widget.onMenu(context, null),
        onTap: widget.onTap,
        child: SizedBox(
          width: _EpisodeShelf._width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      NetImage(url: ep.thumbnail, icon: Icons.tv_rounded),
                      AnimatedOpacity(
                        opacity: _hover ? 1 : 0,
                        duration: Motion.fast,
                        child: const ColoredBox(
                          color: Color(0x73000000),
                          child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 44),
                        ),
                      ),
                      WatchedBadge(ep.id),
                      if (widget.started != null && !widget.started!.upNext)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: LinearProgressIndicator(
                            value: widget.started!.progress,
                            minHeight: 4,
                            color: accent,
                            backgroundColor: Colors.white24,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '${ep.episode ?? '?'}. ${ep.title ?? 'Episódio ${ep.episode ?? ''}'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, height: 1.3),
              ),
              const SizedBox(height: 2),
              Text(_subtitle, style: const TextStyle(fontSize: 13, color: Colors.white54)),
            ],
          ),
        ),
      ),
    );
  }
}

class _EpisodeSearch extends StatelessWidget {
  const _EpisodeSearch({required this.initial, required this.onChanged});

  final String initial;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextFormField(
    initialValue: initial,
    onChanged: onChanged,
    style: const TextStyle(fontSize: 14),
    decoration: InputDecoration(
      isDense: true,
      hintText: 'Nome ou número',
      prefixIcon: const Icon(Icons.search_rounded, size: 18),
      prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 36),
      contentPadding: const EdgeInsets.symmetric(vertical: 10),
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.08),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
    ),
  );
}

/// Painel que entra pela direita, com o resto da página escurecido.
class _Drawer extends StatefulWidget {
  const _Drawer({required this.open, required this.width, required this.onClose, required this.builder});

  final bool open;
  final double width;
  final VoidCallback onClose;
  final WidgetBuilder builder;

  @override
  State<_Drawer> createState() => _DrawerState();
}

class _DrawerState extends State<_Drawer> {
  // Fechando, mostra o que tinha: a página já esqueceu o episódio.
  Widget? _last;

  @override
  Widget build(BuildContext context) {
    if (widget.open) _last = widget.builder(context);
    return IgnorePointer(
      ignoring: !widget.open,
      child: ExcludeFocus(
        excluding: !widget.open,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              onTap: widget.onClose,
              child: AnimatedOpacity(
                opacity: widget.open ? 1 : 0,
                duration: Motion.medium,
                child: const ColoredBox(color: Color(0x99000000)),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: AnimatedSlide(
                offset: Offset(widget.open ? 0 : 1, 0),
                duration: Motion.medium,
                curve: Motion.curve,
                child: Container(
                  width: widget.width,
                  height: double.infinity,
                  decoration: const BoxDecoration(
                    color: Color(0xFF1B1B1B),
                    border: Border(left: BorderSide(color: Colors.white10)),
                  ),
                  // Material próprio: os botões pintam o realce nele.
                  child: Material(type: MaterialType.transparency, child: _last),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Uma fonte: qualidade em destaque, detalhes do arquivo e disponibilidade.
class _SourceRow extends StatefulWidget {
  const _SourceRow({
    required this.stream,
    required this.addon,
    required this.rank,
    required this.ranking,
    required this.onPlay,
  });

  final api.StreamItem stream;
  final String? addon;
  final sources.SourceRank? rank;
  final bool ranking;
  final VoidCallback onPlay;

  @override
  State<_SourceRow> createState() => _SourceRowState();
}

class _SourceRowState extends State<_SourceRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.stream;
    final name = (s.name ?? (s.isTorrent ? 'Torrent' : 'Link')).split('\n').map((l) => l.trim()).join(' ');
    final pt = ptAudioOfStream(s);
    return Pressable(
      behavior: HitTestBehavior.opaque,
      onHighlight: (v) => setState(() => _hover = v),
      onTap: widget.onPlay,
      child: Container(
        padding: const EdgeInsets.fromLTRB(28, 14, 20, 14),
        decoration: BoxDecoration(
          color: _hover ? Colors.white.withValues(alpha: 0.07) : null,
          border: const Border(bottom: BorderSide(color: Color(0x12FFFFFF))),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 5,
                children: [
                  Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  if (pt != PtAudio.no)
                    Text(
                      pt == PtAudio.yes ? 'Áudio em português' : 'Português, talvez só na legenda',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: pt == PtAudio.yes ? const Color(0xFF3DDC84) : Colors.white60,
                      ),
                    ),
                  if (s.description != null)
                    Text(
                      s.description!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, height: 1.4, color: Colors.white60),
                    ),
                  if (s.isTorrent) _Availability(rank: widget.rank, ranking: widget.ranking),
                  if (widget.addon != null)
                    Text(widget.addon!, style: const TextStyle(fontSize: 12.5, color: Colors.white38)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            AnimatedOpacity(
              opacity: _hover ? 1 : 0.25,
              duration: Motion.fast,
              child: const Icon(Icons.play_arrow_rounded, size: 26),
            ),
          ],
        ),
      ),
    );
  }
}

/// Caixa baixa dos controles do painel.
class _Box extends StatelessWidget {
  const _Box({required this.child, this.color});

  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
    height: 32,
    padding: const EdgeInsets.symmetric(horizontal: 11),
    decoration: BoxDecoration(
      color: color ?? Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Center(widthFactor: 1, child: child),
  );
}

class _Toggle extends StatelessWidget {
  const _Toggle({required this.label, required this.on, required this.onTap});

  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: on,
    child: Pressable(
      onTap: onTap,
      child: _Box(
        color: on ? Colors.white : null,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: on ? const Color(0xFF141414) : Colors.white70,
          ),
        ),
      ),
    ),
  );
}

class _PlainButton extends StatelessWidget {
  const _PlainButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(
      backgroundColor: Colors.white.withValues(alpha: 0.12),
      foregroundColor: Colors.white,
      minimumSize: const Size(0, 46),
      padding: const EdgeInsets.symmetric(horizontal: 22),
      textStyle: appText(size: 15, weight: FontWeight.w700),
    ),
    onPressed: onPressed,
    child: Text(label),
  );
}
