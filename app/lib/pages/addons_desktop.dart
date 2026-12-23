part of 'addons_page.dart';

/// Addons no computador, nas mesmas linhas dos Ajustes. A ordem muda arrastando
/// pela alça; o resto fica no menu de cada um.
class _DesktopAddons extends StatelessWidget {
  const _DesktopAddons(this.page);

  final _AddonsPageState page;

  @override
  Widget build(BuildContext context) {
    final addons = page._addons;
    final movable = (addons?.length ?? 0) > 1 && !page._busy;
    return Scaffold(
      body: PageBody(
        maxWidth: 860,
        children: [
          const PageHeader(
            title: 'Addons',
            subtitle: 'De onde vêm os catálogos, as informações e as fontes dos vídeos.',
          ),
          DeskRow(
            title: 'Adicionar addon',
            about: 'Cole o endereço. São os mesmos usados no Stremio.',
            control: DeskValueButton(
              label: page._installing ? 'Instalando…' : 'Adicionar',
              onPressed: page._installing ? null : page._askUrl,
            ),
          ),
          if (page._error != null) ...[const SizedBox(height: 16), FailureCard(error: page._error!)],
          if (addons == null && page._error == null) ...const [SizedBox(height: 24), Skeleton(height: 160)],
          if (addons != null && addons.isEmpty)
            const EmptyState(icon: Icons.extension_off_rounded, message: 'Nenhum addon instalado.'),
          if (addons != null && addons.isNotEmpty) ...[
            const DeskGroup('Instalados'),
            if (addons.length > 1)
              const Text(
                'Quem está em cima é consultado primeiro. Arraste para mudar a ordem.',
                style: TextStyle(fontSize: 13, color: Colors.white60),
              ),
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              proxyDecorator: (child, _, _) => Material(color: const Color(0xFF242424), child: child),
              itemCount: addons.length,
              onReorderItem: page._reorder,
              itemBuilder: (context, i) => _row(addons[i], i, movable),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(api.AddonInfo addon, int i, bool movable) {
    // Só o domínio: a URL completa pode conter configurações pessoais (chaves).
    final host = Uri.tryParse(addon.manifestUrl)?.host ?? '';
    return DeskRow(
      key: ValueKey(addon.id),
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          ReorderableDragStartListener(
            index: i,
            enabled: movable,
            child: MouseRegion(
              cursor: movable ? SystemMouseCursors.grab : MouseCursor.defer,
              child: Icon(
                Icons.drag_indicator_rounded,
                size: 20,
                color: movable ? Colors.white54 : Colors.white12,
              ),
            ),
          ),
          _AddonLogo(addon, size: 44),
        ],
      ),
      title: addon.name,
      about: [_offers(addon), ?addon.description?.trim()].where((l) => l.isNotEmpty).join('\n'),
      aboutLines: 3,
      control: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          // Largura fixa: um endereço comprido não espreme a descrição.
          SizedBox(
            width: 190,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  host,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: Colors.white54),
                ),
                Text('v${addon.version}', style: const TextStyle(fontSize: 13, color: Colors.white38)),
              ],
            ),
          ),
          Builder(
            builder: (button) => IconButton(
              tooltip: 'Opções',
              onPressed: page._busy ? null : () => page._openAddon(addon, i, anchor: button),
              icon: const Icon(Icons.more_vert_rounded, size: 20, color: Colors.white70),
            ),
          ),
        ],
      ),
    );
  }
}
