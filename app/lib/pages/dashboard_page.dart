import 'package:material_ui/material_ui.dart';

import '../src/rust/api/settings.dart' as settings;
import '../util/device.dart';
import '../util/time.dart';
import '../widgets/common.dart';
import '../widgets/desk_rows.dart';
import '../widgets/focus_tile.dart';
import '../widgets/panel.dart';

/// Painel: como as reproduções estão indo neste aparelho — quanto demora para
/// começar, se trava, velocidade e pares — e a lista das últimas sessões.
/// Tudo medido aqui; nada sai dele.
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  late settings.SessionSummary _summary = settings.sessionSummary();
  late List<settings.SessionEntry> _sessions = settings.sessionList();

  void _reload() => setState(() {
    _summary = settings.sessionSummary();
    _sessions = settings.sessionList();
  });

  Future<void> _clear() async {
    final ok = await showPanel<bool>(
      context: context,
      builder: (context) => AppPanel(
        title: const Text('Apagar o registro de sessões?'),
        content: const Text(
          'O Painel volta a ficar vazio. O histórico que dá nota às fontes e o '
          '"Continuar assistindo" não são afetados.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Apagar')),
        ],
      ),
    );
    if (ok != true) return;
    await settings.clearSessionLog();
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    final desktop = isWide(context);
    final ok = s.sessions - s.failed;
    return Scaffold(
      body: PageBody(
        maxWidth: desktop ? 800 : 1080,
        children: [
          PageHeader(
            title: Device.isPhone && !desktop || isCompact(context) ? 'Painel' : 'Estatísticas',
            subtitle: s.sessions == 0
                ? 'As estatísticas aparecem depois que você assistir algo'
                : 'Últimas ${s.sessions} reproduções ${Device.here}',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(tooltip: 'Atualizar', onPressed: _reload, icon: const Icon(Icons.refresh_rounded)),
                if (s.sessions > 0)
                  IconButton(
                    tooltip: 'Apagar registro',
                    onPressed: _clear,
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
              ],
            ),
          ),
          if (s.sessions == 0)
            const EmptyState(
              icon: Icons.insights_rounded,
              message: 'Nenhuma reprodução registrada ainda.\nAssista a algo e volte aqui.',
            )
          else ...[
            LayoutBuilder(
              builder: (context, c) {
                final cols = c.maxWidth > 900 ? 3 : (c.maxWidth > 560 ? 2 : 1);
                final w = (c.maxWidth - (cols - 1) * 14) / cols;
                final cards = [
                  _Stat(
                    icon: Icons.play_circle_outline_rounded,
                    label: 'Reproduções',
                    value: '$ok',
                    hint: s.failed == 0 ? 'nenhuma falhou' : '${s.failed} não chegaram a tocar',
                    good: s.failed == 0,
                  ),
                  _Stat(
                    icon: Icons.timer_outlined,
                    label: 'Início típico',
                    value: s.medianTtffMs < 0 ? '—' : _secs(s.medianTtffMs.toInt()),
                    hint: 'do clique até o primeiro quadro',
                    good: s.medianTtffMs >= 0 && s.medianTtffMs < 8000,
                  ),
                  _Stat(
                    icon: Icons.pause_circle_outline_rounded,
                    label: 'Tempo travado',
                    value: s.stallRatio < 0 ? '—' : '${_num(s.stallRatio * 100)}%',
                    hint: s.stallRatio < 0 ? 'assista mais para medir' : 'do tempo assistido',
                    good: s.stallRatio >= 0 && s.stallRatio < 0.01,
                  ),
                  _Stat(
                    icon: Icons.speed_rounded,
                    label: 'Velocidade típica',
                    value: s.medianSpeedMibs < 0 ? '—' : '${_num(s.medianSpeedMibs)} MiB/s',
                    hint: 'média de cada sessão',
                  ),
                  _Stat(
                    icon: Icons.hub_rounded,
                    label: 'Pares conectados',
                    value: s.medianPeakPeers < 0 ? '—' : '${s.medianPeakPeers}',
                    hint: 'pico típico por vídeo',
                  ),
                  _Stat(
                    icon: Icons.schedule_rounded,
                    label: 'Tempo assistido',
                    value: _duration(s.watchedMs.toInt()),
                    hint: 'somando as sessões',
                  ),
                ];
                if (desktop) {
                  return Column(
                    children: [
                      for (final c in cards)
                        DeskRow(title: c.label, about: _sentence(c.hint), control: DeskValue(c.value)),
                    ],
                  );
                }
                // Celular em pé: dois a dois, com a mesma altura em cada par.
                if (isCompact(context)) {
                  return Column(
                    spacing: 12,
                    children: [
                      for (var i = 0; i < cards.length; i += 2)
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 12,
                            children: [
                              Expanded(child: cards[i]),
                              Expanded(child: cards[i + 1]),
                            ],
                          ),
                        ),
                    ],
                  );
                }
                return Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [for (final card in cards) SizedBox(width: w, child: card)],
                );
              },
            ),
            if (desktop) ...[
              const SizedBox(height: 8),
              const DeskGroup('Últimas sessões'),
              for (final e in _sessions.take(60)) _SessionRow(entry: e),
            ] else ...[
              const SizedBox(height: 24),
              SectionCard(
                icon: Icons.history_rounded,
                title: 'Últimas sessões',
                subtitle: Device.isTv
                    ? 'OK em uma mostra os detalhes.'
                    : Device.isPhone
                    ? 'Toque em uma para ver detalhes.'
                    : 'Passe o mouse para ver detalhes.',
                child: Column(children: [for (final e in _sessions.take(60)) _SessionRow(entry: e)]),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

String _sentence(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}.';

String _num(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

String _secs(int ms) => '${_num(ms / 1000)} s';

String _duration(int ms) {
  final d = Duration(milliseconds: ms);
  if (d.inHours > 0) return '${d.inHours} h ${d.inMinutes.remainder(60)} min';
  return '${d.inMinutes} min';
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.label, required this.value, required this.hint, this.good});

  final IconData icon;
  final String label;
  final String value;
  final String hint;

  /// Verde quando bom; neutro quando não há critério.
  final bool? good;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = good == true ? const Color(0xFF3DDC84) : Colors.white70;
    final muted = theme.colorScheme.onSurfaceVariant;
    final number = Text(value, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800));
    final about = Text(hint, style: theme.textTheme.bodySmall?.copyWith(color: muted));
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(corner(20)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 12),
          // Número comprido encolhe em vez de quebrar a linha.
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: number),
          const SizedBox(height: 4),
          Text(label, style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          about,
        ],
      ),
    );
  }
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({required this.entry});

  final settings.SessionEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final e = entry;
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final chips = <String>[
      if (e.failed) 'não tocou',
      if (!e.failed && e.ttffMs >= 0) 'início ${_secs(e.ttffMs.toInt())}',
      if (!e.failed && e.avgSpeedMibs >= 0) '${_num(e.avgSpeedMibs)} MiB/s',
      if (e.peakPeers > 0) e.peakPeers == 1 ? '1 par' : '${e.peakPeers} pares',
      if (!e.failed && e.watchedMs > 0) _duration(e.watchedMs.toInt()),
      if (e.stalls > 0) '${e.stalls} ${e.stalls == 1 ? 'travada' : 'travadas'}',
    ];
    final tip = [
      'Começou ${relativeTime(e.startedAt.toInt())}',
      if (e.readyMs >= 0) 'Torrent pronto em ${_secs(e.readyMs.toInt())}',
      if (e.ttffMs >= 0) 'Primeiro quadro em ${_secs(e.ttffMs.toInt())}',
      if (e.stallMs > 0) 'Travado por ${_secs(e.stallMs.toInt())}',
      if (e.trackers > 0) '${e.trackers} trackers usados',
      'Torrent ${e.infoHash.length > 12 ? e.infoHash.substring(0, 12) : e.infoHash}…',
    ].join('\n');
    final Color dot = e.failed
        ? const Color(0xFFFF6B6B)
        : e.stalls == 0
        ? const Color(0xFF3DDC84)
        : const Color(0xFFFFB74D);
    if (Device.isTv) {
      return TvRow(
        title: e.name,
        about: chips.join(', '),
        value: relativeTime(e.startedAt.toInt()),
        leading: CircleAvatar(radius: 5, backgroundColor: dot),
        onTap: () => showPanel<void>(
          context: context,
          builder: (context) => AppPanel(
            title: Text(e.name),
            content: Text(tip),
            actions: [
              FilledButton(
                autofocus: true,
                onPressed: () => Navigator.pop(context),
                child: const Text('Fechar'),
              ),
            ],
          ),
        ),
      );
    }
    if (isWide(context)) {
      return Tooltip(
        message: tip,
        triggerMode: Device.isPhone ? TooltipTriggerMode.tap : null,
        showDuration: Device.isPhone ? const Duration(seconds: 6) : null,
        waitDuration: const Duration(milliseconds: 400),
        child: DeskRow(
          leading: CircleAvatar(radius: 4, backgroundColor: dot),
          title: e.name,
          about: chips.join(', '),
          control: Text(relativeTime(e.startedAt.toInt()), style: muted),
        ),
      );
    }
    return Tooltip(
      message: tip,
      triggerMode: Device.isPhone ? TooltipTriggerMode.tap : null,
      showDuration: Device.isPhone ? const Duration(seconds: 6) : null,
      waitDuration: const Duration(milliseconds: 400),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(shape: BoxShape.circle, color: dot),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(chips.join('  ·  '), style: muted),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(relativeTime(e.startedAt.toInt()), style: muted),
          ],
        ),
      ),
    );
  }
}
