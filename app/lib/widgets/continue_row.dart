import 'package:material_ui/material_ui.dart';

import '../pages/detail_page.dart';
import '../pages/player_page.dart';
import '../player/watch_history.dart';
import '../util/device.dart';
import 'common.dart';
import 'panel.dart';
import 'pressable.dart';
import 'side_nav.dart' show accent;
import 'smooth_scroll.dart';

/// Celular em pé e computador: cartões deitados, com a imagem de fundo do
/// título. TV: capas, como nas outras fileiras.
bool _isWide(BuildContext context) => isCompact(context) || !Device.isAndroid;
double _wideWidth(BuildContext context) => isCompact(context) ? 240 : 304;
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

  @override
  void dispose() {
    _scroll.dispose();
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
                                          : Device.isAndroid
                                          ? theme.textTheme.headlineSmall
                                          : theme.textTheme.titleLarge)
                                      ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (entries.length > 5 && !isCompact(context)) ...[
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
                      height: _isWide(context) ? _wideHeight(context) + 60 : posterHeightOf(context) + 76,
                      child: ListView.separated(
                        controller: _scroll,
                        scrollDirection: Axis.horizontal,
                        clipBehavior: Clip.none,
                        padding: EdgeInsets.fromLTRB(RowInset.of(context), 6, 40, 0),
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => SizedBox(width: isCompact(context) ? 12 : 18),
                        itemBuilder: (context, i) =>
                            _ContinueCard(key: ValueKey(entries[i].target.metaId), entry: entries[i]),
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
  const _ContinueCard({super.key, required this.entry});

  final WatchEntry entry;

  @override
  State<_ContinueCard> createState() => _ContinueCardState();
}

class _ContinueCardState extends State<_ContinueCard> {
  bool _hover = false;

  void _resume() {
    final e = widget.entry;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerPage(
          title: e.playerTitle,
          stream: e.stream,
          backdrop: e.target.background,
          logo: e.target.logo,
          target: e.target,
        ),
      ),
    );
  }

  /// "T2E1 · faltam 50 min".
  String get _subtitle {
    final e = widget.entry;
    final t = e.target;
    final remaining = e.durationMs - e.positionMs;
    final left = Duration(milliseconds: remaining < 0 ? 0 : remaining);
    return [
      if (t.season != null && t.episode != null) 'T${t.season}E${t.episode}',
      if (e.durationMs > 0)
        'faltam ${_formatLeft(left)}'
      else
        'parou em ${_formatLeft(Duration(milliseconds: e.positionMs))}',
    ].join('  ·  ');
  }

  /// Segurar a capa (toque longo ou OK no controle): detalhes e remover.
  Future<void> _menu() async {
    final t = widget.entry.target;
    final theme = Theme.of(context);
    final code = t.season != null && t.episode != null ? ' T${t.season}E${t.episode}' : '';
    final pick = await showOptions<String>(
      context,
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
                  _subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
      options: [
        AppOption('play', 'Continuar$code', icon: Icons.play_arrow_rounded),
        const AppOption('details', 'Ver detalhes', icon: Icons.info_outline_rounded),
        const AppOption('remove', 'Remover da lista', icon: Icons.delete_outline_rounded, danger: true),
      ],
    );
    if (!mounted) return;
    if (pick == 'play') _resume();
    if (pick == 'details') _details();
    if (pick == 'remove') WatchHistory.instance.remove(t.metaId);
  }

  void _details() {
    final t = widget.entry.target;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DetailPage(
          kind: t.kind,
          id: t.metaId,
          name: t.name,
          poster: t.poster,
          initialVideoId: t.season != null ? t.videoId : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final e = widget.entry;
    final t = e.target;
    final posterHeight = posterHeightOf(context);
    final posterWidth = posterHeight * 2 / 3;
    final subtitle = _subtitle;

    if (_isWide(context)) return _wide(theme, e, subtitle);

    return Pressable(
      onHighlight: (v) => setState(() => _hover = v),
      onLongPress: _menu,
      onTap: _resume,
      child: SizedBox(
        width: posterWidth,
        child: Column(
          children: [
            AnimatedScale(
              scale: _hover ? 1.05 : 1,
              duration: Motion.fast,
              curve: Motion.curve,
              child: Container(
                width: posterWidth,
                height: posterHeight,
                foregroundDecoration: tvRing(_hover, 16),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(16)),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      NetImage(url: t.poster ?? t.background),
                      // Escurece embaixo para a barra aparecer.
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Color(0x99000000)],
                            stops: [0.65, 1],
                          ),
                        ),
                      ),
                      AnimatedOpacity(
                        opacity: _hover ? 1 : 0,
                        duration: Motion.fast,
                        child: Container(
                          color: Colors.black.withValues(alpha: 0.3),
                          alignment: Alignment.center,
                          child: Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.black.withValues(alpha: 0.35),
                              border: Border.all(color: Colors.white, width: 2.5),
                            ),
                            child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 40),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 14,
                        right: 14,
                        bottom: 14,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: e.progress,
                            minHeight: 5,
                            color: Colors.white,
                            backgroundColor: Colors.white30,
                          ),
                        ),
                      ),
                      // Só no mouse: no toque e na TV, segure para ver as opções.
                      if (_hover && !Device.isAndroid) ...[
                        Positioned(
                          top: 8,
                          left: 8,
                          child: _MiniButton(
                            icon: Icons.info_outline_rounded,
                            tooltip: 'Detalhes',
                            onTap: _details,
                          ),
                        ),
                        Positioned(
                          top: 8,
                          right: 8,
                          child: _MiniButton(
                            icon: Icons.close_rounded,
                            tooltip: 'Remover de "Continuar assistindo"',
                            onTap: () => WatchHistory.instance.remove(t.metaId),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              t.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _wide(ThemeData theme, WatchEntry e, String subtitle) {
    final t = e.target;
    return SizedBox(
      width: _wideWidth(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Pressable(
            onHighlight: (v) => setState(() => _hover = v),
            onLongPress: _menu,
            onTap: _resume,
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
                    if (_hover || Device.isAndroid)
                      const Center(
                        child: CircleAvatar(
                          radius: 22,
                          backgroundColor: Color(0x99141414),
                          child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 28),
                        ),
                      ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: LinearProgressIndicator(
                        value: e.progress,
                        minHeight: 4,
                        color: accent,
                        backgroundColor: Colors.white24,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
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
              IconButton(
                tooltip: 'Opções',
                onPressed: _menu,
                icon: const Icon(Icons.more_vert_rounded, size: 20, color: Colors.white70),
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

class _MiniButton extends StatelessWidget {
  const _MiniButton({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.55),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, size: 18, color: Colors.white),
          ),
        ),
      ),
    );
  }
}
