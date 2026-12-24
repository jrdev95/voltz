import 'package:material_ui/material_ui.dart';

import '../src/rust/api/app.dart' as core;
import '../src/rust/api/player.dart' as player;
import '../src/rust/api/sources.dart' as sources;
import '../src/rust/api/trackers.dart';
import '../util/device.dart';
import '../util/time.dart';
import '../widgets/common.dart';
import '../util/app_error.dart';
import '../widgets/desk_rows.dart';
import '../widgets/focus_tile.dart';
import '../widgets/panel.dart';

part 'trackers_desktop.dart';
part 'trackers_tv.dart';

/// Status da lista de trackers e trackers/listas personalizados.
/// Todos os números vêm do core em Rust.
class TrackerStatusPage extends StatefulWidget {
  const TrackerStatusPage({super.key});

  @override
  State<TrackerStatusPage> createState() => _TrackerStatusPageState();
}

class _TrackerStatusPageState extends State<TrackerStatusPage> {
  TrackerStatus? _status;
  String? _fatalError; // erro ao ler/salvar no disco (falha de rede não cai aqui)
  bool _updating = false;
  bool _busy = false; // adicionando/removendo item personalizado

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final status = await trackerStatus();
      if (!mounted) return;
      setState(() => _status = status);
      // Lista vencida (ou primeira execução): atualiza sozinho.
      if (status.updateDue) await _update();
    } catch (e) {
      if (mounted) setState(() => _fatalError = e.toString());
    }
  }

  Future<void> _update() async {
    if (_updating) return;
    setState(() => _updating = true);
    try {
      final status = await updateTrackers();
      if (mounted) setState(() => _status = status);
    } catch (e) {
      if (mounted) setState(() => _fatalError = e.toString());
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  /// Roda uma ação que devolve o status novo; erro vira aviso embaixo.
  Future<bool> _run(Future<TrackerStatus> Function() action, {String? done}) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      final status = await action();
      if (!mounted) return true;
      setState(() => _status = status);
      if (done != null) _toast(done);
      return true;
    } catch (e) {
      if (mounted) showFailureToast(context, 'Falha', e);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    if (Device.isTv) return _TvTrackers(this);
    if (isWide(context)) return _DesktopTrackers(this);
    final status = _status;
    final lastSuccess = status?.lastSuccess?.toInt();
    return Scaffold(
      body: PageBody(
        children: [
          PageHeader(
            title: 'Trackers',
            subtitle: lastSuccess == null
                ? 'Listas públicas que ajudam a achar mais pares'
                : 'Listas atualizadas ${relativeTime(lastSuccess)} · renovam a cada 24 h',
            trailing: isCompact(context)
                ? IconButton(
                    tooltip: 'Atualizar agora',
                    onPressed: _updating || status == null ? null : _update,
                    icon: _updating
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded),
                  )
                : FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: _updating || status == null ? null : _update,
                    icon: _updating
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded),
                    label: Text(_updating ? 'Atualizando…' : 'Atualizar agora'),
                  ),
          ),
          if (_fatalError != null) FailureCard(error: _fatalError!),
          if (status == null && _fatalError == null) ...const [
            Skeleton(height: 110),
            SizedBox(height: 16),
            Skeleton(height: 200),
          ],
          if (status != null) ...[
            _StatsRow(status: status),
            const SizedBox(height: 16),
            if (status.lastError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: ErrorCard(
                  title: 'A última atualização falhou',
                  message: AppError.from(status.lastError!).line,
                  hint: status.total > 0 ? 'A lista anterior continua em uso.' : null,
                ),
              ),
            const SectionCard(
              icon: Icons.tune_rounded,
              title: 'Trackers por vídeo',
              subtitle: 'Quantos trackers do VoltzCine entram em cada vídeo, além dos do addon.',
              child: _PresetPicker(),
            ),
            SectionCard(
              icon: Icons.auto_awesome_rounded,
              title: 'Seleção inteligente de fontes',
              subtitle:
                  'Antes de tocar, pergunta aos trackers quantos seeders cada torrent tem de verdade '
                  'e junta com a velocidade que cada fonte já entregou ${Device.here}, para pôr as melhores no topo.',
              child: const _ProbeSwitch(),
            ),
            SectionCard(
              icon: Icons.push_pin_rounded,
              title: 'Seus trackers',
              subtitle: 'Entram sempre, na frente dos baixados. Valem na hora.',
              child: _EditableList(
                hint: 'udp://tracker.exemplo.com:1337/announce',
                addLabel: 'Adicionar',
                emptyText: 'Nenhum tracker seu ainda.',
                icon: Icons.hub_rounded,
                items: status.customTrackers,
                busy: _busy,
                onAdd: (v) => _run(() => addCustomTracker(url: v), done: 'Tracker adicionado'),
                onRemove: (v) => _run(() => removeCustomTracker(url: v)),
              ),
            ),
            SectionCard(
              icon: Icons.playlist_add_rounded,
              title: 'Suas listas',
              subtitle: 'Arquivos com um tracker por linha (https://), baixados junto com as listas padrão.',
              child: _EditableList(
                hint: 'https://exemplo.com/trackers.txt',
                addLabel: 'Adicionar lista',
                emptyText: 'Nenhuma lista sua ainda.',
                icon: Icons.list_alt_rounded,
                items: status.customSources,
                busy: _busy || _updating,
                onAdd: (v) => _run(() => addCustomSource(url: v), done: 'Lista adicionada e baixada'),
                onRemove: (v) => _run(() => removeCustomSource(url: v)),
              ),
            ),
            if (status.sources.isNotEmpty)
              SectionCard(
                icon: Icons.cloud_download_rounded,
                title: 'Fontes',
                subtitle: 'Quantos trackers novos cada lista trouxe na última atualização.',
                child: _SourcesList(sources: status.sources),
              ),
          ],
          const SizedBox(height: 12),
          _Footer(),
        ],
      ),
    );
  }
}

class _PresetPicker extends StatefulWidget {
  const _PresetPicker();

  @override
  State<_PresetPicker> createState() => _PresetPickerState();
}

class _PresetPickerState extends State<_PresetPicker> {
  late String _preset = player.getTrackerPreset();

  static const _hints = {
    'light': '20 melhores: menos tráfego, bom para torrents populares.',
    'balanced': '60: equilíbrio entre alcance e tráfego.',
    'max': 'Todos: acha mais pares, ajuda em torrents raros. Recomendado.',
  };

  Future<void> _set(String value) async {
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SegmentedButton<String>(
          expandedInsets: isCompact(context) ? EdgeInsets.zero : null, // celular: largura toda
          showSelectedIcon: false,
          segments: [
            for (final (value, label, icon) in const [
              ('light', 'Leve', Icons.eco_rounded),
              ('balanced', 'Equilibrado', Icons.balance_rounded),
              ('max', 'Máximo', Icons.rocket_launch_rounded),
            ])
              ButtonSegment(value: value, label: Text(label), icon: isCompact(context) ? null : Icon(icon)),
          ],
          selected: {_preset},
          onSelectionChanged: (s) => _set(s.first),
        ),
        const SizedBox(height: 10),
        AnimatedSwitcher(
          duration: Motion.fast,
          child: Text(
            _hints[_preset] ?? '',
            key: ValueKey(_preset),
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.status});

  final TrackerStatus status;

  @override
  Widget build(BuildContext context) {
    Widget pair(Widget a, Widget b) => Row(
      spacing: 12,
      children: [
        Expanded(child: a),
        Expanded(child: b),
      ],
    );
    final first = pair(
      _StatTile(label: 'Ativos', value: status.total, highlight: true),
      _StatTile(label: 'Das listas', value: status.downloaded),
    );
    final second = pair(
      _StatTile(label: 'Seus', value: status.customTrackers.length),
      _StatTile(label: 'Descartados', value: status.discarded),
    );
    // Quatro em linha; no celular em pé, dois a dois.
    return isCompact(context) ? Column(spacing: 12, children: [first, second]) : pair(first, second);
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value, this.highlight = false});

  final String label;
  final int value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(corner(20)),
        color: Colors.white.withValues(alpha: highlight ? 0.12 : 0.05),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // O número "conta" até o valor novo quando muda.
          TweenAnimationBuilder<double>(
            tween: Tween(end: value.toDouble()),
            duration: Motion.slow,
            curve: Motion.curve,
            builder: (context, v, _) => Text(
              v.round().toString(),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: highlight ? colors.onSurface : colors.primary,
              ),
            ),
          ),
          Text(label, style: theme.textTheme.labelLarge?.copyWith(color: colors.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// Campo + botão para adicionar, itens com botão de remover.
class _EditableList extends StatefulWidget {
  const _EditableList({
    required this.hint,
    required this.addLabel,
    required this.emptyText,
    required this.icon,
    required this.items,
    required this.busy,
    required this.onAdd,
    required this.onRemove,
  });

  final String hint;
  final String addLabel;
  final String emptyText;
  final IconData icon;
  final List<String> items;
  final bool busy;

  /// Devolve `true` se deu certo (aí o campo é limpo).
  final Future<bool> Function(String) onAdd;
  final Future<bool> Function(String) onRemove;

  @override
  State<_EditableList> createState() => _EditableListState();
}

class _EditableListState extends State<_EditableList> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final value = _controller.text.trim();
    if (value.isEmpty || widget.busy) return;
    if (await widget.onAdd(value)) _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AddFieldRow(
          field: TextField(
            controller: _controller,
            enabled: !widget.busy,
            style: const TextStyle(fontFamily: 'Consolas', fontFamilyFallback: ['monospace']),
            decoration: InputDecoration(
              hintText: widget.hint,
              isDense: true,
              filled: true,
              fillColor: colors.surfaceContainerHigh,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
            onSubmitted: (_) => _add(),
          ),
          button: FilledButton.tonalIcon(
            onPressed: widget.busy ? null : _add,
            icon: const Icon(Icons.add_rounded),
            label: Text(widget.addLabel),
          ),
        ),
        const SizedBox(height: 10),
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.curve,
          alignment: Alignment.topCenter,
          child: widget.items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    widget.emptyText,
                    style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                  ),
                )
              : Column(
                  children: [
                    for (final item in widget.items)
                      Container(
                        key: ValueKey(item),
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.only(left: 12),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(widget.icon, size: 18, color: colors.primary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: SelectableText(
                                item,
                                maxLines: 1,
                                style: const TextStyle(
                                  fontFamily: 'Consolas',
                                  fontFamilyFallback: ['monospace'],
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Remover',
                              onPressed: widget.busy ? null : () => widget.onRemove(item),
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _SourcesList extends StatelessWidget {
  const _SourcesList({required this.sources});

  final List<SourceInfo> sources;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final maxNew = sources.fold<int>(1, (m, s) => s.newTrackers > m ? s.newTrackers : m);
    return Column(
      children: [
        for (final s in sources)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Icon(
                  s.ok ? Icons.check_circle_rounded : Icons.error_rounded,
                  color: s.ok ? Colors.green : colors.error,
                  size: 22,
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 190,
                  child: Text(s.name, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyLarge),
                ),
                Expanded(
                  child: s.ok
                      ? TweenAnimationBuilder<double>(
                          tween: Tween(end: s.newTrackers / maxNew),
                          duration: Motion.slow,
                          curve: Motion.curve,
                          builder: (context, v, _) => ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: v,
                              minHeight: 8,
                              backgroundColor: colors.surfaceContainerHigh,
                            ),
                          ),
                        )
                      : Text(
                          s.error == null ? 'falhou' : AppError.from(s.error!).line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
                        ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 48,
                  child: Text(
                    s.ok ? '+${s.newTrackers}' : '',
                    textAlign: TextAlign.end,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Footer extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Column(
      children: [
        Text('VoltzCine ${core.appVersion()}', style: style),
        SelectableText(core.dataDir(), style: style),
      ],
    );
  }
}

class _ProbeSwitch extends StatefulWidget {
  const _ProbeSwitch();

  @override
  State<_ProbeSwitch> createState() => _ProbeSwitchState();
}

class _ProbeSwitchState extends State<_ProbeSwitch> {
  bool _on = sources.getProbeSources();

  Future<void> _set(bool v) async {
    setState(() => _on = v);
    try {
      await sources.setProbeSources(enabled: v);
    } catch (e) {
      if (!mounted) return;
      setState(() => _on = !v);
      showFailureToast(context, 'Falha ao salvar', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _on,
          onChanged: _set,
          title: const Text('Verificar disponibilidade real nos trackers'),
          subtitle: Text(
            _on
                ? 'Ligado: leva até ~3 s ao abrir os streams; a lista aparece antes e reordena sozinha.'
                : 'Desligado: usa só o número anunciado pelo addon e o histórico ${Device.isAndroid ? 'deste aparelho' : 'deste PC'}.',
          ),
        ),
        Text(
          'A consulta envia aos trackers públicos só o código de cada torrent (o mesmo que o player '
          'envia ao tocar). O histórico de velocidade fica apenas ${Device.here}.',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
