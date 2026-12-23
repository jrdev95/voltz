part of 'addons_page.dart';

/// Addons na TV: uma linha por addon. OK abre as ações.
class _TvAddons extends StatelessWidget {
  const _TvAddons(this.page);

  final _AddonsPageState page;

  @override
  Widget build(BuildContext context) {
    final addons = page._addons;
    return Scaffold(
      body: PageBody(
        maxWidth: 860,
        children: [
          const PageHeader(title: 'Addons', subtitle: 'Quem está em cima é consultado primeiro.'),
          TvRow(
            title: page._installing ? 'Instalando…' : 'Adicionar addon',
            about: 'O endereço é o mesmo usado no Stremio.',
            icon: Icons.add_rounded,
            onTap: page._installing ? null : page._askUrl,
          ),
          const SizedBox(height: 12),
          if (page._error != null) FailureCard(error: page._error!),
          if (addons == null && page._error == null) const Skeleton(height: 160),
          if (addons != null)
            for (final (i, a) in addons.indexed)
              TvRow(
                key: ValueKey(a.id),
                title: a.name,
                about: _offers(a),
                leading: _AddonLogo(a, size: 48),
                onTap: () => page._openAddon(a, i),
              ),
        ],
      ),
    );
  }
}
