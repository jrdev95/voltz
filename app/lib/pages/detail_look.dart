part of 'detail_page.dart';

/// Página do título no celular em pé, nos visuais Material, HyperOS e Nothing:
/// capa em destaque, o botão de assistir logo abaixo e as melhores fontes na
/// própria página.
class _LookDetail extends StatelessWidget {
  const _LookDetail(this.page);

  final _DetailPageState page;

  static const _gutter = 16.0;

  String? get _poster => page._meta?.poster ?? page.widget.preview?.poster ?? page.widget.poster;

  String? get _wide => page._meta?.background ?? page.widget.preview?.background;

  @override
  Widget build(BuildContext context) {
    return CoverTheme(
      url: _poster ?? _wide,
      child: SmoothTheme(
        child: Builder(
          builder: (context) {
            page._themed = context;
            final meta = page._meta;
            final look = Look.of(context);
            final safe = MediaQuery.paddingOf(context);
            return Scaffold(
              body: Stack(
                children: [
                  CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(child: _header(context, look)),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(_gutter, 16, _gutter, 0),
                        sliver: SliverToBoxAdapter(child: _body(context, look)),
                      ),
                      if (meta != null && meta.videos.isNotEmpty)
                        ..._MobileDetail(page)._episodes(context, meta),
                      SliverToBoxAdapter(child: SizedBox(height: 32 + safe.bottom)),
                    ],
                  ),
                  Positioned(
                    top: safe.top + 8,
                    left: 12,
                    child: LookCard(
                      radius: look.kind == AppLook.material ? 18 : 26,
                      color: switch (look.kind) {
                        AppLook.nothing => Colors.black,
                        AppLook.hyper => look.bar,
                        _ => look.bar,
                      },
                      blur: true,
                      child: IconButton(
                        tooltip: 'Voltar',
                        style: IconButton.styleFrom(fixedSize: const Size.square(50)),
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _title(Look look, double size, TextAlign align) => Text(
    page._meta?.name ?? page.widget.name,
    maxLines: 3,
    overflow: TextOverflow.ellipsis,
    textAlign: align,
    style: look.display(size).copyWith(color: Colors.white),
  );

  /// "2026 · 2 h 10 min · ★ 8,1".
  Widget _facts(Look look, TextAlign align) {
    final meta = page._meta;
    final preview = page.widget.preview;
    final rating = meta?.imdbRating ?? preview?.imdbRating;
    final release = meta?.releaseInfo ?? preview?.releaseInfo;
    return Text(
      [
        if (release != null && release.isNotEmpty) release,
        ?meta?.runtime,
        if (rating != null && rating != 'N/A') '★ ${rating.replaceAll('.', ',')}',
        if (meta != null) ...meta.genres.take(2),
      ].join('  ·  '),
      textAlign: align,
      style: TextStyle(color: look.muted, fontSize: 14, height: 1.4),
    );
  }

  Widget _header(BuildContext context, Look look) {
    final screen = MediaQuery.sizeOf(context);
    final top = MediaQuery.paddingOf(context).top;
    final poster = _poster ?? _wide;
    switch (look.kind) {
      case AppLook.material:
        final size = math.min(screen.width - 48, screen.height * 0.4);
        return Padding(
          padding: EdgeInsets.fromLTRB(_gutter, top + 8, _gutter, 0),
          child: Column(
            children: [
              ClipPath(
                clipper: const CookieClipper(),
                child: SizedBox.square(
                  dimension: size,
                  child: NetImage(url: poster, alignment: const Alignment(0, -0.6)),
                ),
              ),
              const SizedBox(height: 8),
              _title(look, 40, TextAlign.center),
              const SizedBox(height: 6),
              _facts(look, TextAlign.center),
            ],
          ),
        );
      case AppLook.hyper:
        final height = (screen.height * 0.32).clamp(200.0, 300.0);
        return Padding(
          padding: EdgeInsets.fromLTRB(_gutter, top + 16, _gutter, 0),
          child: Column(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: const [
                    BoxShadow(color: Color(0x80000000), blurRadius: 40, offset: Offset(0, 18)),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(30),
                  child: SizedBox(
                    width: height * 2 / 3,
                    height: height,
                    child: NetImage(url: poster),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              _title(look, 32, TextAlign.center),
              const SizedBox(height: 4),
              _facts(look, TextAlign.center),
            ],
          ),
        );
      default:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: top + (screen.height * 0.34).clamp(220.0, 320.0),
              width: double.infinity,
              child: NetImage(url: _wide ?? _poster, icon: Icons.image),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(_gutter + 4, 18, _gutter + 4, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _title(look, 44, TextAlign.start),
                  const SizedBox(height: 6),
                  _facts(look, TextAlign.start),
                ],
              ),
            ),
          ],
        );
    }
  }

  Widget _body(BuildContext context, Look look) {
    final meta = page._meta;
    final description = meta?.description ?? page.widget.preview?.description;
    final about = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (description != null && description.isNotEmpty) _ReadMore(description),
        if (meta != null && meta.cast.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              'Com ${meta.cast.take(4).join(', ')}',
              style: TextStyle(color: look.muted, fontSize: 13, height: 1.5),
            ),
          ),
      ],
    );
    final glass = look.kind == AppLook.hyper;
    final empty = (description == null || description.isEmpty) && (meta?.cast.isEmpty ?? true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // O histórico muda ao voltar do player: "Assistir" vira "Continuar".
        ListenableBuilder(listenable: WatchHistory.instance, builder: (context, _) => _actions(look)),
        const SizedBox(height: 16),
        if (!empty)
          glass
              ? LookCard(
                  child: Padding(padding: const EdgeInsets.fromLTRB(18, 14, 18, 14), child: about),
                )
              : Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: about),
        if (page._metaError != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: FailureCard(error: page._metaError!),
          ),
        if (meta?.trailerYtId != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(0, 48)),
              onPressed: () => page._openTrailer(meta!.trailerYtId!),
              icon: const Icon(Icons.movie_creation_outlined, size: 20),
              label: const Text('Ver trailer'),
            ),
          ),
        if (meta != null && !page._isSeries) ..._sources(look),
      ],
    );
  }

  Widget _actions(Look look) {
    final go = _MainAction.of(page);
    final split = look.kind == AppLook.material;
    final round = look.kind == AppLook.nothing ? 32.0 : 34.0;
    const near = Radius.circular(10);
    final movie = !page._isSeries && page._meta != null;
    final far = Radius.circular(round);
    final hint = go.started || go.best == null ? null : _describeStream(page, go.best!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: split ? 4 : 10,
          children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: look.play,
                  foregroundColor: look.onPlay,
                  minimumSize: const Size(0, 62),
                  shape: RoundedRectangleBorder(
                    borderRadius: split && movie
                        ? BorderRadius.horizontal(left: far, right: near)
                        : BorderRadius.all(far),
                  ),
                  textStyle: appText(size: 17, weight: FontWeight.w700),
                ),
                onPressed: go.busy ? null : go.onPressed,
                icon: go.busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70),
                      )
                    : const Icon(Icons.play_arrow_rounded, size: 28),
                label: Text(go.label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
            if (movie)
              IconButton(
                tooltip: 'Todas as fontes',
                style: IconButton.styleFrom(
                  backgroundColor: split
                      ? look.play
                      : look.kind == AppLook.nothing
                      ? look.bar
                      : look.card,
                  foregroundColor: split ? look.onPlay : Colors.white,
                  fixedSize: const Size(62, 62),
                  shape: RoundedRectangleBorder(
                    borderRadius: split
                        ? BorderRadius.horizontal(left: near, right: far)
                        : BorderRadius.all(far),
                  ),
                ),
                onPressed: page._openSourcesSheet,
                icon: Icon(split ? Icons.keyboard_arrow_down_rounded : Icons.layers_outlined, size: 26),
              ),
          ],
        ),
        // O que o botão vai tocar, para não ser uma surpresa.
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: look.muted, fontSize: 13),
            ),
          ),
      ],
    );
  }

  /// Filmes: as três melhores fontes, e o resto no painel.
  List<Widget> _sources(Look look) {
    final order = page._bestOrder(page._streams ?? const []);
    if (order.isEmpty) return const [];
    final rows = [
      for (final (i, (_, s)) in order.take(3).indexed)
        _SourceTile(
          stream: s,
          seeders: page._rankOf(s)?.seeders,
          best: i == 0,
          first: i == 0,
          onTap: () => page._play(s),
        ),
    ];
    final title = Text(
      'Fontes',
      style: look.kind == AppLook.material
          ? look.display(18).copyWith(color: Colors.white)
          : const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
    );
    return [
      const SizedBox(height: 24),
      if (look.kind == AppLook.hyper)
        LookCard(
          child: Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(padding: const EdgeInsets.fromLTRB(18, 0, 18, 4), child: title),
                ...rows,
              ],
            ),
          ),
        )
      else ...[
        Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 10), child: title),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: look.kind == AppLook.material ? 4 : 8,
          children: rows,
        ),
      ],
      if (order.length > rows.length)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(0, 48)),
            onPressed: page._openSourcesSheet,
            child: Text('Ver todas (${order.length})'),
          ),
        ),
    ];
  }
}

/// Uma fonte em linha curta: qualidade, tamanho e quantos seeders.
class _SourceTile extends StatelessWidget {
  const _SourceTile({
    required this.stream,
    required this.seeders,
    required this.best,
    required this.first,
    required this.onTap,
  });

  final api.StreamItem stream;

  /// `null` ou negativo: ainda não se sabe.
  final int? seeders;
  final bool best;
  final bool first;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final colors = Theme.of(context).colorScheme;
    final facts = streamFacts('${stream.name ?? ''} ${stream.description ?? ''}');
    final known = seeders != null && seeders! >= 0;
    final name = (stream.name ?? (stream.isTorrent ? 'Torrent' : 'Link')).split('\n').first.trim();
    final pt = ptAudioOfStream(stream) == PtAudio.yes;
    final (Color bg, Color fg, Color dim) = switch (look.kind) {
      AppLook.material when best => (
        colors.secondaryContainer,
        colors.onSecondaryContainer,
        colors.onSecondaryContainer,
      ),
      AppLook.material => (look.card, Colors.white, look.muted),
      AppLook.nothing when best => (Colors.white, Colors.black, const Color(0xFF444444)),
      AppLook.nothing => (look.card, Colors.white, look.muted),
      _ => (Colors.transparent, Colors.white, look.muted),
    };
    final about = [
      if (facts.quality != null) name,
      ?facts.size,
      if (known) '$seeders ${seeders == 1 ? 'seeder' : 'seeders'}',
      if (pt) 'português',
    ].join('  ·  ');
    final nothing = look.kind == AppLook.nothing;
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: switch (look.kind) {
          AppLook.material => BorderRadius.vertical(
            top: Radius.circular(first ? 26 : 8),
            bottom: const Radius.circular(8),
          ),
          AppLook.nothing => BorderRadius.circular(24),
          _ => BorderRadius.zero,
        },
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            child: Row(
              spacing: 12,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 64, maxWidth: 130),
                  child: Text(
                    facts.quality ?? name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: nothing && facts.quality != null
                        ? look.display(24).copyWith(color: fg)
                        : TextStyle(color: fg, fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
                Expanded(
                  child: Text(
                    about,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: dim, fontSize: 13, height: 1.35),
                  ),
                ),
                if (nothing && known)
                  CustomPaint(
                    size: StrengthPainter.size,
                    painter: StrengthPainter(strengthDots(seeders!, StrengthPainter.total), fg),
                  )
                else if (best && !nothing)
                  Icon(Icons.check_rounded, size: 22, color: look.kind == AppLook.hyper ? look.accent : fg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
