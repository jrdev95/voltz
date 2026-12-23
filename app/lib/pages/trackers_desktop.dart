part of 'trackers_page.dart';

/// Trackers no computador, nas mesmas linhas do resto dos Ajustes.
class _DesktopTrackers extends StatefulWidget {
  const _DesktopTrackers(this.page);

  final _TrackerStatusPageState page;

  @override
  State<_DesktopTrackers> createState() => _DesktopTrackersState();
}

class _DesktopTrackersState extends State<_DesktopTrackers> {
  static const _presets = {'light': 'Leve', 'balanced': 'Equilibrado', 'max': 'Máximo'};

  late String _preset = player.getTrackerPreset();

  Future<void> _setPreset(String value) async {
    final previous = _preset;
    setState(() => _preset = value);
    try {
      await player.setTrackerPreset(preset: value);
    } catch (e) {
      if (!mounted) return;
      setState(() => _preset = previous);
      showFailureToast(context, 'Falha ao salvar', e);
    }
  }

  Future<void> _add(String title, String help, Future<TrackerStatus> Function(String) action) async {
    final url = await askText(
      context,
      title: title,
      label: 'Endereço',
      help: help,
      initial: '',
      action: 'Adicionar',
    );
    if (url != null && url.isNotEmpty) await widget.page._run(() => action(url), done: 'Adicionado');
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    final status = page._status;
    final last = status?.lastSuccess?.toInt();
    final busy = page._busy || page._updating;
    return Scaffold(
      body: PageBody(
        maxWidth: 800,
        children: [
          const PageHeader(
            title: 'Trackers',
            subtitle: 'Listas públicas que ajudam a achar mais pares para cada vídeo.',
          ),
          if (page._fatalError != null) FailureCard(error: page._fatalError!),
          if (status == null && page._fatalError == null) const Skeleton(height: 200),
          if (status != null) ...[
            DeskRow(
              title: 'Trackers ativos',
              about:
                  '${status.downloaded} das listas e ${status.customTrackers.length} seus. '
                  '${status.discarded} descartados por erro ou repetição.',
              control: DeskValue('${status.total}'),
            ),
            DeskRow(
              title: 'Atualizar listas',
              about: last == null
                  ? 'Ainda não baixadas.'
                  : 'Atualizadas ${relativeTime(last)}. Renovam sozinhas a cada 24 h.',
              control: DeskValueButton(
                label: page._updating ? 'Atualizando…' : 'Atualizar',
                onPressed: page._updating ? null : page._update,
              ),
            ),
            DeskRow(
              title: 'Trackers por vídeo',
              about: _PresetPickerState._hints[_preset] ?? '',
              control: PopupMenuButton<String>(
                tooltip: '',
                position: PopupMenuPosition.under,
                initialValue: _preset,
                onSelected: _setPreset,
                itemBuilder: (_) => [
                  for (final e in _presets.entries)
                    PopupMenuItem(value: e.key, height: 40, child: Text(e.value)),
                ],
                child: DeskValueBox(label: _presets[_preset] ?? _preset, icon: Icons.expand_more_rounded),
              ),
            ),
            if (status.lastError != null) ...[
              const SizedBox(height: 16),
              ErrorCard(
                title: 'A última atualização falhou',
                message: AppError.from(status.lastError!).line,
                hint: status.total > 0 ? 'A lista anterior continua em uso.' : null,
              ),
            ],
            const DeskGroup('Seus'),
            DeskRow(
              title: 'Trackers',
              about: 'Entram sempre, na frente dos baixados. Valem na hora.',
              control: DeskValueButton(
                label: 'Adicionar',
                onPressed: busy
                    ? null
                    : () => _add(
                        'Adicionar um tracker',
                        'Exemplo: udp://tracker.exemplo.com:1337/announce',
                        (u) => addCustomTracker(url: u),
                      ),
              ),
            ),
            for (final t in status.customTrackers)
              DeskRow(
                title: t,
                control: DeskValueButton(
                  label: 'Remover',
                  onPressed: busy ? null : () => page._run(() => removeCustomTracker(url: t)),
                ),
              ),
            DeskRow(
              title: 'Listas',
              about: 'Arquivos com um tracker por linha, baixados junto com as listas padrão.',
              control: DeskValueButton(
                label: 'Adicionar',
                onPressed: busy
                    ? null
                    : () => _add(
                        'Adicionar uma lista',
                        'Exemplo: https://exemplo.com/trackers.txt',
                        (u) => addCustomSource(url: u),
                      ),
              ),
            ),
            for (final s in status.customSources)
              DeskRow(
                title: s,
                control: DeskValueButton(
                  label: 'Remover',
                  onPressed: busy ? null : () => page._run(() => removeCustomSource(url: s)),
                ),
              ),
            if (status.sources.isNotEmpty) const DeskGroup('De onde vieram'),
            for (final s in status.sources)
              DeskRow(
                title: s.name,
                about: s.ok
                    ? ''
                    : s.error == null
                    ? 'Não respondeu na última atualização.'
                    : AppError.from(s.error!).line,
                control: DeskValue(s.ok ? '+${s.newTrackers}' : 'Falhou'),
              ),
          ],
        ],
      ),
    );
  }
}
