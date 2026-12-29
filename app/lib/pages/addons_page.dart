import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../src/rust/api/addons.dart' as api;
import '../util/device.dart';
import '../util/look.dart';
import '../widgets/common.dart';
import '../widgets/desk_rows.dart';
import '../widgets/focus_tile.dart';
import '../widgets/panel.dart';

part 'addons_desktop.dart';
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

  /// Soltou o addon em outro lugar da lista. Mostra já a nova ordem;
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

  /// Painel com o endereço do addon. Se a instalação falhar, o que foi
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
            if (Device.isTv)
              TvInput(
                controller: _controller,
                hint: 'https://…/manifest.json',
                kind: 'url',
                onSubmitted: (_) => confirm(context),
              )
            else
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
                onEditingComplete: () {}, // continua no campo se não fechar
                onSubmitted: (_) => confirm(context),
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

  /// Ações de um addon. No computador, um menu em cima do botão de [anchor].
  Future<void> _openAddon(api.AddonInfo addon, int index, {BuildContext? anchor}) async {
    final last = (_addons?.length ?? 1) - 1;
    final action = await showOptions<String>(
      anchor ?? context,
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
    return isWide(context) ? _DesktopAddons(this) : _MobileAddons(this);
  }
}
