import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../src/rust/api/addons.dart' as api;
import '../util/device.dart';
import '../widgets/common.dart';
import '../widgets/focus_tile.dart';
import '../widgets/panel.dart';

part 'addons_mobile.dart';
part 'addons_tv.dart';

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
    // Sem endereço não há o que instalar: o painel continua aberto.
    void confirm(BuildContext context) {
      if (_controller.text.trim().isNotEmpty) Navigator.pop(context, true);
    }

    final ok = await showPanel<bool>(
      context: context,
      builder: (context) => AppPanel(
        title: const Text('Adicionar addon'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Cole o endereço do addon. São os mesmos usados no Stremio.'),
            const SizedBox(height: 16),
            TvFieldKeys(
              isEmpty: () => _controller.text.isEmpty,
              child: TextField(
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
                onEditingComplete: () {}, // continua no campo se não fechar
                onSubmitted: (_) => confirm(context),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => confirm(context), child: const Text('Instalar')),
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
    if (Device.isTv) return _TvAddons(this);
    if (isCompact(context)) return _MobileAddons(this);
    final addons = _addons;
    return Scaffold(
      body: PageBody(
        children: [
          PageHeader(
            title: 'Addons',
            subtitle: addons == null
                ? 'Fontes de catálogos, informações e streams'
                : '${addons.length} instalado${addons.length == 1 ? '' : 's'}. '
                      'Quem está em cima é consultado primeiro.',
          ),
          SectionCard(
            icon: Icons.add_link_rounded,
            title: 'Instalar addon',
            subtitle: 'Cole o endereço do addon. São os mesmos usados no Stremio.',
            child: AddFieldRow(
              field: TextField(
                controller: _controller,
                enabled: !_installing,
                decoration: InputDecoration(
                  hintText: 'https://.../manifest.json',
                  prefixIcon: const Icon(Icons.link_rounded),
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
      icon: const Icon(Icons.delete_outline_rounded),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 28,
                  child: Text(
                    '$position',
                    style: theme.textTheme.titleMedium?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ),
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(corner(16)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: NetImage(url: addon.logo, fit: BoxFit.contain, icon: Icons.extension_rounded),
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
                      if (_offers(addon).isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          _offers(addon),
                          style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ],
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
