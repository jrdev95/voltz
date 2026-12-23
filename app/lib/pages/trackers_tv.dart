part of 'trackers_page.dart';

/// Trackers na TV: tudo em linhas; digitar só ao escolher adicionar.
class _TvTrackers extends StatefulWidget {
  const _TvTrackers(this.page);

  final _TrackerStatusPageState page;

  @override
  State<_TvTrackers> createState() => _TvTrackersState();
}

class _TvTrackersState extends State<_TvTrackers> {
  static const _presets = {'light': 'Leve (20)', 'balanced': 'Equilibrado (60)', 'max': 'Máximo (todos)'};

  late String _preset = player.getTrackerPreset();

  Future<void> _pickPreset() async {
    final picked = await showOptions<String>(
      context,
      title: 'Trackers por vídeo',
      options: [for (final e in _presets.entries) AppOption(e.key, e.value, selected: e.key == _preset)],
    );
    if (picked == null) return;
    try {
      await player.setTrackerPreset(preset: picked);
      if (mounted) setState(() => _preset = picked);
    } catch (e) {
      if (mounted) showFailureToast(context, 'Falha ao salvar', e);
    }
  }

  Future<void> _add(String title, Future<TrackerStatus> Function(String) action) async {
    final url = await askText(context, title: title, label: 'Endereço', initial: '', action: 'Adicionar');
    if (url != null && url.isNotEmpty) await widget.page._run(() => action(url), done: 'Adicionado');
  }

  Future<void> _remove(String url, Future<TrackerStatus> Function(String) action) async {
    final ok = await showOptions<bool>(
      context,
      title: url,
      options: const [AppOption(true, 'Remover', icon: Icons.delete_outline_rounded, danger: true)],
    );
    if (ok == true) await widget.page._run(() => action(url));
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    final status = page._status;
    final last = status?.lastSuccess?.toInt();
    return Scaffold(
      body: PageBody(
        children: [
          PageHeader(
            title: 'Trackers',
            subtitle: status == null
                ? 'Listas públicas que ajudam a achar mais pares'
                : '${status.total} ativos, ${status.discarded} descartados',
          ),
          if (page._fatalError != null) FailureCard(error: page._fatalError!),
          if (status == null && page._fatalError == null) const Skeleton(height: 200),
          if (status != null) ...[
            TvRow(
              title: 'Atualizar listas',
              about: last == null ? 'Ainda não baixadas.' : 'Atualizadas ${relativeTime(last)}.',
              value: page._updating ? 'Atualizando…' : 'Atualizar',
              onTap: page._updating ? null : page._update,
            ),
            TvRow(
              title: 'Trackers por vídeo',
              about: 'Mais trackers acham mais pares, com um pouco mais de tráfego.',
              value: _presets[_preset] ?? _preset,
              onTap: _pickPreset,
            ),
            TvRow(
              title: 'Adicionar um tracker',
              icon: Icons.add_rounded,
              onTap: () => _add('Adicionar um tracker', (u) => addCustomTracker(url: u)),
            ),
            TvRow(
              title: 'Adicionar uma lista',
              icon: Icons.playlist_add_rounded,
              onTap: () => _add('Adicionar uma lista', (u) => addCustomSource(url: u)),
            ),
            for (final t in status.customTrackers)
              TvRow(
                title: t,
                about: 'Tracker seu',
                value: 'Remover',
                onTap: () => _remove(t, (u) => removeCustomTracker(url: u)),
              ),
            for (final s in status.customSources)
              TvRow(
                title: s,
                about: 'Lista sua',
                value: 'Remover',
                onTap: () => _remove(s, (u) => removeCustomSource(url: u)),
              ),
          ],
        ],
      ),
    );
  }
}
