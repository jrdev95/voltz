import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../src/rust/api/addons.dart' as api;
import '../util/device.dart';
import '../widgets/common.dart';
import '../widgets/panel.dart';
import '../widgets/side_nav.dart' show accent;

part 'addons_mobile.dart';

/// Instalar, ordenar e remover addons.
class AddonsPage extends StatefulWidget {
  const AddonsPage({super.key, required this.onChanged});

  /// Avisado quando a lista muda (para a tela inicial recarregar os catálogos).
  final VoidCallback onChanged;

  @override
  State<AddonsPage> createState() => _AddonsPageState();
}

class _AddonsPageState extends State<AddonsPage> {
  final _controller = TextEditingController();
  List<api.AddonInfo>? _addons;
  String? _error;
  bool _installing = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await api.listAddons();
      if (mounted) setState(() => _addons = list);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _install() async {
    final url = _controller.text.trim();
    if (url.isEmpty || _installing) return;
    setState(() => _installing = true);
    var retry = false;
    try {
      final addon = await api.installAddon(manifestUrl: url);
      _controller.clear();
      await _load();
      widget.onChanged();
      if (mounted) _toast('${addon.name} instalado');
    } catch (e) {
      if (mounted) {
        setState(() => _installing = false);
        retry = await showFailure(context, 'Falha ao adicionar addon', e);
      }
    } finally {
      if (mounted) setState(() => _installing = false);
    }
    if (retry && mounted) await _install();
  }

  Future<void> _move(api.AddonInfo addon, int delta) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final list = await api.moveAddon(id: addon.id, delta: delta);
      if (mounted) setState(() => _addons = list);
      widget.onChanged();
    } catch (e) {
      if (mounted) showFailureToast(context, 'Falha ao mudar a ordem', e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Celular: soltou o addon em outro lugar da lista. Mostra já a nova ordem;
  /// se não salvar, volta a que estava.
  Future<void> _reorder(int from, int to) async {
    final before = _addons;
    if (before == null || from == to || _busy) return;
    final addon = before[from];
    setState(() {
      _busy = true;
      _addons = [...before]
        ..removeAt(from)
        ..insert(to, addon);
    });
    try {
      final list = await api.moveAddon(id: addon.id, delta: to - from);
      if (mounted) setState(() => _addons = list);
      widget.onChanged();
    } catch (e) {
      if (mounted) {
        setState(() => _addons = before);
        showFailureToast(context, 'Falha ao mudar a ordem', e);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Celular: painel com o endereço do addon. Se a instalação falhar, o que foi
  /// digitado continua lá na próxima vez.
  Future<void> _askUrl() async {
    final ok = await showPanel<bool>(
      context: context,
      builder: (context) => AppPanel(
        title: const Text('Adicionar addon'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Cole o endereço do addon. São os mesmos usados no Stremio.'),
            const SizedBox(height: 16),
            TextField(
              controller: _controller,
              autofocus: true,
              autocorrect: false,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: 'https://…/manifest.json',
                suffixIcon: IconButton(
                  tooltip: 'Colar',
                  onPressed: () async {
                    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
                    if (text != null && text.isNotEmpty) _controller.text = text;
                  },
                  icon: const Icon(Icons.content_paste_rounded),
                ),
              ),
              onSubmitted: (_) => Navigator.pop(context, true),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Instalar')),
        ],
      ),
    );
    if (ok == true && mounted) await _install();
  }

  /// Celular: detalhes e ações de um addon.
  Future<void> _openAddon(api.AddonInfo addon, int index) async {
    final last = (_addons?.length ?? 1) - 1;
    final action = await showOptions<String>(
      context,
      title: addon.name,
      header: _AddonSheetHeader(addon),
      options: [
        if (index > 0) const AppOption('first', 'Consultar primeiro', icon: Icons.vertical_align_top_rounded),
        if (index < last)
          const AppOption('last', 'Consultar por último', icon: Icons.vertical_align_bottom_rounded),
        const AppOption('remove', 'Remover', icon: Icons.delete_outline_rounded, danger: true),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case 'first':
        await _reorder(index, 0);
      case 'last':
        await _reorder(index, last);
      case 'remove':
        await _remove(addon);
    }
  }

  Future<void> _remove(api.AddonInfo addon) async {
    final confirmed = await showPanel<bool>(
      context: context,
      builder: (context) => AppPanel(
        icon: const Icon(Icons.delete_outline_rounded),
        title: Text('Remover ${addon.name}?'),
        content: Text(
          addon.resources.contains('meta') && (_addons?.length ?? 0) <= 2
              ? 'Este addon fornece capas e informações dos títulos. Sem ele, partes '
                    'do app podem ficar vazias. Dá para instalar de novo pela URL.'
              : 'Dá para instalar de novo depois pela URL.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remover')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await api.removeAddon(id: addon.id);
      await _load();
      widget.onChanged();
    } catch (e) {
      if (mounted) showFailureToast(context, 'Falha ao remover addon', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isCompact(context)) return _MobileAddons(this);
    final addons = _addons;
    return Scaffold(
      body: PageBody(
        children: [
          PageHeader(
            icon: Icons.extension_rounded,
            title: 'Addons',
            subtitle: addons == null
                ? 'Fontes de catálogos, informações e streams'
                : '${addons.length} instalado${addons.length == 1 ? '' : 's'} · '
                      'a ordem define quem é consultado primeiro',
          ),
          SectionCard(
            icon: Icons.add_link_rounded,
            title: 'Instalar addon',
            subtitle: 'Cole a URL do manifest.json do addon (as mesmas do ecossistema Stremio).',
            child: AddFieldRow(
              field: TextField(
                controller: _controller,
                enabled: !_installing,
                decoration: InputDecoration(
                  hintText: 'https://.../manifest.json',
                  prefixIcon: const Icon(Icons.link_rounded),
                  filled: true,
                  fillColor: Theme.of(context).colorScheme.surfaceContainerHigh,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
                onSubmitted: (_) => _install(),
              ),
              button: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                onPressed: _installing ? null : _install,
                icon: _installing
                    ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.download_rounded),
                label: const Text('Instalar'),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (_error != null) FailureCard(error: _error!),
          if (addons == null && _error == null) ...const [
            Skeleton(height: 120),
            SizedBox(height: 12),
            Skeleton(height: 120),
          ],
          if (addons != null && addons.isEmpty)
            const EmptyState(icon: Icons.extension_off_rounded, message: 'Nenhum addon instalado.'),
          if (addons != null)
            for (var i = 0; i < addons.length; i++)
              _AddonCard(
                key: ValueKey(addons[i].id),
                addon: addons[i],
                position: i + 1,
                isFirst: i == 0,
                isLast: i == addons.length - 1,
                busy: _busy,
                onUp: () => _move(addons[i], -1),
                onDown: () => _move(addons[i], 1),
                onRemove: () => _remove(addons[i]),
              ),
        ],
      ),
    );
  }
}

class _AddonCard extends StatelessWidget {
  const _AddonCard({
    super.key,
    required this.addon,
    required this.position,
    required this.isFirst,
    required this.isLast,
    required this.busy,
    required this.onUp,
    required this.onDown,
    required this.onRemove,
  });

  final api.AddonInfo addon;
  final int position;
  final bool isFirst;
  final bool isLast;
  final bool busy;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // Só o domínio: a URL completa pode conter configurações pessoais (chaves).
    final host = Uri.tryParse(addon.manifestUrl)?.host ?? '';
    final move = [
      IconButton(
        tooltip: 'Subir (consultado antes)',
        onPressed: isFirst || busy ? null : onUp,
        icon: const Icon(Icons.keyboard_arrow_up_rounded),
      ),
      IconButton(
        tooltip: 'Descer',
        onPressed: isLast || busy ? null : onDown,
        icon: const Icon(Icons.keyboard_arrow_down_rounded),
      ),
    ];
    final remove = IconButton(
      tooltip: 'Remover',
      onPressed: onRemove,
      icon: Icon(Icons.delete_outline_rounded, color: colors.error),
    );
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: NetImage(url: addon.logo, fit: BoxFit.contain, icon: Icons.extension_rounded),
                    ),
                    Positioned(
                      left: -6,
                      top: -6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: colors.primary,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$position',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              addon.name,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'v${addon.version}',
                            style: theme.textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                      Text(host, style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant)),
                      if (addon.description != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          addon.description!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (addon.catalogs.isNotEmpty)
                            _Capability(
                              icon: Icons.view_carousel_rounded,
                              label: '${addon.catalogs.length} catálogos',
                            ),
                          if (addon.resources.contains('meta'))
                            const _Capability(icon: Icons.info_outline_rounded, label: 'Informações'),
                          if (addon.providesStreams)
                            const _Capability(
                              icon: Icons.play_circle_outline_rounded,
                              label: 'Streams',
                              strong: true,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(children: move),
                remove,
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Capability extends StatelessWidget {
  const _Capability({required this.icon, required this.label, this.strong = false});

  final IconData icon;
  final String label;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fg = strong ? colors.primary : colors.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: strong ? colors.primary.withValues(alpha: 0.14) : colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: fg),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
