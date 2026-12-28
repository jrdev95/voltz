import 'package:material_ui/material_ui.dart';

import '../pages/detail_page.dart';
import '../pages/player_page.dart';
import '../player/watch_history.dart';
import '../util/device.dart';
import 'common.dart';
import 'panel.dart';
import 'player_controls.dart' show formatClock;
import 'pressable.dart';
import 'smooth_scroll.dart';
import 'tv_shelf.dart';
import 'look_shapes.dart';
import 'look_surface.dart';
import '../util/look.dart';

part 'continue_look.dart';

/// Cartões deitados, com a imagem de fundo do título.
double _wideWidth(BuildContext context) => isCompact(context)
    ? 240
    : !isWide(context)
    ? 256
    : 304;
double _wideHeight(BuildContext context) => _wideWidth(context) * 9 / 16;

/// "Continuar assistindo": capas com a barra de progresso; clicar volta ao
/// vídeo de onde parou. Some quando não há nada no histórico.
class ContinueWatchingRow extends StatefulWidget {
  const ContinueWatchingRow({super.key});

  @override
  State<ContinueWatchingRow> createState() => _ContinueWatchingRowState();
}

class _ContinueWatchingRowState extends State<ContinueWatchingRow> {
  final _scroll = SmoothScrollController();
  final _first = FocusNode();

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
    final look = Look.of(context);
    final styled = isCompact(context) && !look.isVoltz;
    return ListenableBuilder(
      listenable: WatchHistory.instance,
      builder: (context, _) {
        final entries = WatchHistory.instance.entries;
        return AnimatedSize(
          // Sem recorte: o recorte cortava o topo do título e o zoom das capas.
          clipBehavior: Clip.none,
          duration: Motion.medium,
          curve: Motion.curve,
          alignment: Alignment.topCenter,
          child: entries.isEmpty
              ? const SizedBox(width: double.infinity)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(RowInset.of(context), 8, 40, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Continuar assistindo',
                              style:
                                  (isCompact(context)
                                          ? theme.textTheme.titleMedium
                                          : theme.textTheme.titleLarge)
                                      ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (entries.length > 5 && (!Device.isAndroid || isWide(context))) ...[
                            IconButton(
                              onPressed: () => _page(-1),
                              icon: const Icon(Icons.chevron_left_rounded),
                            ),
                            IconButton(
                              onPressed: () => _page(1),
                              icon: const Icon(Icons.chevron_right_rounded),
                            ),
                          ],
                        ],
                      ),
                    ),
                    SizedBox(
                      height: styled ? _lookRowHeight(look.kind) : _wideHeight(context) + 60,
                      child: TvShelf(
                        scroll: _scroll,
                        first: _first,
                        child: ListView.separated(
                          controller: _scroll,
                          scrollDirection: Axis.horizontal,
                          clipBehavior: Clip.none,
                          padding: EdgeInsets.fromLTRB(RowInset.of(context), 6, 40, 0),
                          itemCount: entries.length,
                          separatorBuilder: (_, _) => SizedBox(width: isCompact(context) ? 12 : 18),
                          itemBuilder: (context, i) => _ContinueCard(
                            key: ValueKey(entries[i].target.metaId),
                            entry: entries[i],
                            focusNode: i == 0 ? _first : null,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}

class _ContinueCard extends StatefulWidget {
  const _ContinueCard({super.key, required this.entry, this.focusNode});

  final FocusNode? focusNode;
  final WatchEntry entry;

  @override
  State<_ContinueCard> createState() => _ContinueCardState();
}

class _ContinueCardState extends State<_ContinueCard> {
  bool _hover = false;
  bool _nameHover = false;

  void _resume() {
    final e = widget.entry;
    // Por baixo do vídeo vai a página do título: é nela que o Voltar cai.
    _details(behindPlayer: true);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerPage(
          title: e.playerTitle,
          stream: e.stream,
          backdrop: e.target.background,
          logo: e.target.logo,
          target: e.target,
          upNext: e.upNext,
        ),
      ),
    );
  }

  /// "T1 EP1  16:10": o episódio (em séries) e onde parou.
  String get _stoppedAt {
    final e = widget.entry;
    final t = e.target;
    return [
      if (t.season != null && t.episode != null) 'T${t.season} EP${t.episode}',
      if (!e.upNext) formatClock(Duration(milliseconds: e.positionMs)),
    ].join('  ');
  }

  /// "Faltam 25 min", "Próximo episódio", ou vazio se a duração não é conhecida.
  String get _left {
    final e = widget.entry;
    if (e.upNext) return 'Próximo episódio';
    if (e.durationMs <= 0) return '';
    final ms = e.durationMs - e.positionMs;
    return 'Faltam ${_formatLeft(Duration(milliseconds: ms < 0 ? 0 : ms))}';
  }

  /// Os 3 pontos, segurar a capa (toque longo ou OK no controle) ou o botão
  /// direito do mouse. O menu abre em [at], ou embaixo do botão de [anchor].
  Future<void> _menu({BuildContext? anchor, Offset? at}) async {
    final t = widget.entry.target;
    final theme = Theme.of(context);
    final pick = await showOptions<String>(
      anchor ?? context,
      at: at,
      title: t.name,
      header: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(width: 48, height: 72, child: NetImage(url: t.poster ?? t.background)),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  [_stoppedAt, if (_left.isNotEmpty) _left].join('  ·  '),
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
      options: [
        AppOption('play', widget.entry.resumeLabel, icon: Icons.play_arrow_rounded),
        const AppOption('details', 'Ver detalhes', icon: Icons.info_outline_rounded),
        const AppOption('remove', 'Remover da lista', icon: Icons.delete_outline_rounded, danger: true),
      ],
    );
    if (!mounted) return;
    if (pick == 'play') _resume();
    if (pick == 'details') _details();
    if (pick == 'remove') WatchHistory.instance.remove(t.metaId);
  }

  void _details({bool behindPlayer = false}) {
    final t = widget.entry.target;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DetailPage(
          kind: t.kind,
          id: t.metaId,
          name: t.name,
          poster: t.poster,
          behindPlayer: behindPlayer,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final look = Look.of(context);
    final e = widget.entry;
    if (isCompact(context) && !look.isVoltz) return lookCard(look);
    return _wide(theme, e, _left);
  }

  Widget _wide(ThemeData theme, WatchEntry e, String subtitle) {
    final t = e.target;
    return SizedBox(
      width: _wideWidth(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onSecondaryTapUp: (d) => _menu(at: d.globalPosition),
            child: Pressable(
              focusNode: widget.focusNode,
              onHighlight: (v) => setState(() => _hover = v),
              onLongPress: _menu,
              onTap: _resume,
              child: AnimatedScale(
                scale: _hover && Device.isTv ? 1.05 : 1,
                duration: Motion.fast,
                curve: Motion.curve,
                child: Container(
                  foregroundDecoration: tvRing(_hover, corner(16)),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(corner(16)),
                    child: SizedBox(
                      height: _wideHeight(context),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          NetImage(url: t.background ?? t.poster),
                          ColoredBox(color: Color(_hover ? 0x59000000 : 0x26000000)),
                          // Computador: o botão aparece com o mouse em cima.
                          if (_hover || Device.isPhone)
                            const Center(
                              child: CircleAvatar(
                                radius: 22,
                                backgroundColor: Color(0x99141414),
                                child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 28),
                              ),
                            ),
                          Positioned(
                            left: 8,
                            bottom: 12,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xCC141414),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                _stoppedAt,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ),
                          if (!e.upNext)
                            Align(
                              alignment: Alignment.bottomCenter,
                              child: LinearProgressIndicator(
                                value: e.progress,
                                minHeight: 4,
                                color: Look.of(context).accent,
                                backgroundColor: Colors.white24,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                // TV: o controle já tem a capa; aqui seria um foco a mais.
                child: Pressable(
                  behavior: HitTestBehavior.opaque,
                  onTap: Device.isTv ? null : _details,
                  onHighlight: (v) => setState(() => _nameHover = v),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          decoration: _nameHover ? TextDecoration.underline : null,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
              // TV: segurar OK abre as opções.
              if (!Device.isTv)
                Builder(
                  builder: (button) => IconButton(
                    tooltip: 'Opções',
                    onPressed: () => _menu(anchor: button),
                    icon: const Icon(Icons.more_vert_rounded, size: 20, color: Colors.white70),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static String _formatLeft(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    if (h > 0) return '${h}h${m.toString().padLeft(2, '0')}';
    return '${m < 1 ? 1 : m} min';
  }
}
