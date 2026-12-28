part of 'addons_page.dart';

/// Addons no celular em pé: lista limpa, que se reordena segurando e
/// arrastando. Tocar abre os detalhes; adicionar fica ao alcance do polegar.
class _MobileAddons extends StatelessWidget {
  const _MobileAddons(this.page);

  final _AddonsPageState page;

  @override
  Widget build(BuildContext context) {
    final addons = page._addons;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final top = MediaQuery.paddingOf(context).top;
    final look = Look.of(context);
    return Scaffold(
      floatingActionButton: Padding(
        // Acima do menu, quando ele flutua.
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        child: FloatingActionButton.extended(
          onPressed: page._installing ? null : page._askUrl,
          backgroundColor: look.play,
          foregroundColor: look.onPlay,
          icon: page._installing
              ? SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2, color: look.onPlay),
                )
              : const Icon(Icons.add_rounded),
          label: Text(page._installing ? 'Instalando…' : 'Adicionar'),
        ),
      ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 8 + top, 16, 0),
            sliver: SliverToBoxAdapter(
              child: PageHeader(
                title: 'Addons',
                subtitle: (addons?.length ?? 0) > 1
                    ? 'Quem está em cima é consultado primeiro. Segure e arraste para mudar a ordem.'
                    : 'De onde vêm os catálogos, as informações e as fontes.',
              ),
            ),
          ),
          if (page._error != null)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(child: FailureCard(error: page._error!)),
            )
          else if (addons == null)
            const SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: Column(spacing: 8, children: [Skeleton(height: 80), Skeleton(height: 80)]),
              ),
            )
          else if (addons.isEmpty)
            const SliverToBoxAdapter(
              child: EmptyState(
                icon: Icons.extension_off_rounded,
                message: 'Nenhum addon instalado. Toque em Adicionar e cole o endereço de um.',
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverReorderableList(
                itemCount: addons.length,
                onReorderItem: page._reorder,
                proxyDecorator: (child, _, _) => Material(color: Colors.transparent, child: child),
                itemBuilder: (context, i) => ReorderableDelayedDragStartListener(
                  key: ValueKey(addons[i].id),
                  index: i,
                  enabled: !page._busy,
                  child: _MobileAddonRow(
                    addon: addons[i],
                    muted: muted,
                    movable: addons.length > 1,
                    onTap: () => page._openAddon(addons[i], i),
                  ),
                ),
              ),
            ),
          // Espaço para o botão flutuante não cobrir o último.
          SliverToBoxAdapter(child: SizedBox(height: 96 + MediaQuery.paddingOf(context).bottom)),
        ],
      ),
    );
  }
}

/// "Fontes · 3 catálogos · Informações".
String _offers(api.AddonInfo a) => [
  if (a.providesStreams) 'Fontes',
  if (a.catalogs.isNotEmpty) '${a.catalogs.length} catálogo${a.catalogs.length == 1 ? '' : 's'}',
  if (a.resources.contains('meta')) 'Informações',
].join(' · ');

class _AddonLogo extends StatelessWidget {
  const _AddonLogo(this.addon, {required this.size});

  final api.AddonInfo addon;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(size / 4),
      ),
      child: NetImage(url: addon.logo, fit: BoxFit.contain, icon: Icons.extension_rounded),
    );
  }
}

class _MobileAddonRow extends StatelessWidget {
  const _MobileAddonRow({
    required this.addon,
    required this.muted,
    required this.movable,
    required this.onTap,
  });

  final api.AddonInfo addon;
  final Color muted;
  final bool movable;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Look.of(context).sheet,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                _AddonLogo(addon, size: 48),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        addon.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                      Text(
                        _offers(addon),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: muted),
                      ),
                    ],
                  ),
                ),
                if (movable) Icon(Icons.drag_handle_rounded, color: muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Topo do painel de um addon: quem é, de onde vem e o que faz.
class _AddonSheetHeader extends StatelessWidget {
  const _AddonSheetHeader(this.addon);

  final api.AddonInfo addon;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    // Só o domínio: o endereço completo pode ter chaves da pessoa.
    final host = Uri.tryParse(addon.manifestUrl)?.host ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          spacing: 16,
          children: [
            _AddonLogo(addon, size: 56),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(addon.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  Text('$host · v${addon.version}', style: TextStyle(fontSize: 13, color: muted)),
                ],
              ),
            ),
          ],
        ),
        if (addon.description != null) ...[
          const SizedBox(height: 16),
          Text(
            addon.description!,
            maxLines: 6,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 15, height: 1.45, color: muted),
          ),
        ],
        if (_offers(addon).isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(_offers(addon), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ],
      ],
    );
  }
}
