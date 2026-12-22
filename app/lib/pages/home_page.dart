import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../src/rust/api/catalog.dart' as api;
import '../util/device.dart';
import '../util/magnet_link.dart';
import '../widgets/catalog_row_view.dart';
import '../widgets/common.dart';
import '../widgets/continue_row.dart';
import '../widgets/featured_banner.dart';
import '../widgets/mobile_hero.dart';
import '../widgets/side_nav.dart' show SideNav;
import '../widgets/smooth_scroll.dart';
import 'player_page.dart';

/// Tela inicial: destaque em tela cheia, "Continuar assistindo" e as fileiras
/// dos catálogos (cada uma carrega sozinha). No topo, a busca: os resultados
/// aparecem aqui mesmo, no lugar dos catálogos, enquanto se digita; um magnet
/// ou link https colado toca direto.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<api.CatalogRef>? _catalogs;
  String? _error;
  List<api.MetaItem> _featured = const [];
  bool _anyRowLoaded = false; // some com o placeholder do banner se nada tiver imagem
  int _refreshToken = 0;
  final _search = TextEditingController();

  // Busca dentro da tela inicial.
  String _query = '';
  List<api.CatalogRow>? _results;
  String? _searchError;
  bool _searching = false;
  int _searchRequest = 0; // descarta respostas de buscas antigas
  Timer? _debounce;
  final _scroll = SmoothScrollController();
  final _searchScroll = SmoothScrollController();
  // Topo ganha fundo ao rolar. Só ele se redesenha, não a tela inteira.
  final _scrolled = ValueNotifier(false);

  /// Quantas fileiras montar. Na TV começam as primeiras, e as outras vêm
  /// conforme se desce: abrir todas de uma vez carrega dezenas de capas.
  int _rowsShown = Device.isTv ? 3 : 1 << 20;

  bool _onMetrics(ScrollMetrics m) {
    final total = _catalogs?.length ?? 0;
    if (m.axis == Axis.vertical && _rowsShown < total && m.extentAfter < m.viewportDimension * 1.5) {
      setState(() => _rowsShown += 2);
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _loadCatalogs();
    // `positions.last`: na transição entre busca e início pode haver duas listas.
    _scroll.addListener(() => _scrolled.value = _scroll.positions.last.pixels > 40);
  }

  @override
  void dispose() {
    _search.dispose();
    _debounce?.cancel();
    _scroll.dispose();
    _searchScroll.dispose();
    _scrolled.dispose();
    super.dispose();
  }

  Future<void> _loadCatalogs() async {
    try {
      final refs = await api.homeCatalogs();
      if (mounted) setState(() => _catalogs = refs);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  void _refresh() {
    setState(() {
      _featured = const [];
      _anyRowLoaded = false;
      _refreshToken++;
    });
  }

  /// O banner usa a primeira fileira que chegar com imagens de fundo.
  void _onRowLoaded(api.CatalogRow row) {
    if (_featured.isNotEmpty) return;
    final withBg = row.items.where((i) => i.background != null).take(7).toList();
    setState(() {
      _anyRowLoaded = true;
      if (withBg.isNotEmpty) _featured = withBg;
    });
  }

  /// Magnet ou link https: toca direto. Texto: vai para a busca.
  void _submit(String text) {
    final query = text.trim();
    if (query.isEmpty) return;
    final link = parsePastedLink(query);
    if (link != null) {
      _search.clear();
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerPage(title: link.name, stream: link.stream),
        ),
      );
      return;
    }
    if (query.toLowerCase().startsWith('magnet:')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Esse magnet não tem o código do torrent (xt=urn:btih:…).')),
      );
      return;
    }
    _debounce?.cancel();
    _runSearch(query);
  }

  /// Digitando: busca depois de uma pausa curta (2+ letras). Link colado
  /// não dispara busca (toca ao apertar Enter).
  void _onTyping(String text) {
    setState(() {}); // mostra/esconde o ✕
    _debounce?.cancel();
    final q = text.trim();
    if (q.isEmpty) {
      _clearSearch();
      return;
    }
    if (q.length < 2 || parsePastedLink(q) != null || q.toLowerCase().startsWith('magnet:')) return;
    _debounce = Timer(const Duration(milliseconds: 450), () => _runSearch(q));
  }

  Future<void> _runSearch(String query) async {
    final request = ++_searchRequest;
    setState(() {
      _query = query;
      _searching = true;
      _searchError = null;
    });
    try {
      final rows = await api.search(query: query);
      if (mounted && request == _searchRequest) setState(() => _results = rows);
    } catch (e) {
      if (mounted && request == _searchRequest) setState(() => _searchError = e.toString());
    } finally {
      if (mounted && request == _searchRequest) setState(() => _searching = false);
    }
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchRequest++;
    _search.clear();
    setState(() {
      _query = '';
      _results = null;
      _searchError = null;
      _searching = false;
    });
  }

  Widget _searchView() {
    final theme = Theme.of(context);
    final rows = _results;
    Widget body;
    if (_searching && rows == null) {
      body = const Column(children: [SkeletonRow(), SkeletonRow()]);
    } else if (_searchError != null) {
      body = Padding(
        padding: EdgeInsets.fromLTRB(_insetOf(context), 16, 40, 0),
        child: FailureCard(title: 'Falha na busca', error: _searchError!),
      );
    } else if (rows == null || rows.isEmpty) {
      body = EmptyState(icon: Icons.search_off_rounded, message: 'Nada encontrado para "$_query".');
    } else {
      body = Column(children: [for (final r in rows) CatalogRowView(row: r)]);
    }
    return ListView(
      key: const ValueKey('search'),
      controller: _searchScroll,
      padding: EdgeInsets.only(top: 104 + MediaQuery.paddingOf(context).top, bottom: 48),
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(_insetOf(context), 8, 40, 0),
          child: Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(text: 'Resultados para '),
                      TextSpan(
                        text: '“$_query”',
                        style: TextStyle(color: theme.colorScheme.primary),
                      ),
                    ],
                  ),
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              if (_searching)
                const Padding(
                  padding: EdgeInsets.only(right: 12),
                  child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                ),
              TextButton.icon(
                onPressed: _clearSearch,
                icon: const Icon(Icons.arrow_back_rounded),
                label: const Text('Voltar ao início'),
              ),
            ],
          ),
        ),
        AnimatedSwitcher(
          duration: Motion.medium,
          child: KeyedSubtree(key: ValueKey('${rows?.length}/$_searchError/$_query'), child: body),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final catalogs = _catalogs;
    // Altura inteira: fração de pixel deixa uma linha fina no fim da imagem.
    final bannerHeight = (MediaQuery.sizeOf(context).height * 0.72).clamp(480.0, 780.0).roundToDouble();
    // As fileiras sobem um pouco por cima do fim do destaque, como no Stremio.
    // No celular em pé o destaque é um carrossel: as fileiras vêm logo abaixo.
    final compact = isCompact(context);
    final overlap = compact ? 0.0 : 64.0;
    Widget content;
    if (_error != null) {
      content = ListView(
        padding: EdgeInsets.fromLTRB(_insetOf(context), 96, 40, 32),
        children: [FailureCard(error: _error!)],
      );
    } else if (catalogs == null) {
      content = const SizedBox.shrink();
    } else {
      final list = ListView(
        controller: _scroll,
        // Sempre dá para puxar e recarregar, mesmo com pouca coisa na tela.
        physics: compact ? const AlwaysScrollableScrollPhysics() : null,
        padding: EdgeInsets.only(bottom: compact ? 24 : 48),
        children: [
          AnimatedSwitcher(
            duration: Motion.slow,
            child: compact && _featured.isNotEmpty
                ? MobileHero(key: ValueKey(_refreshToken), items: _featured)
                : compact && !_anyRowLoaded && catalogs.isNotEmpty
                ? const MobileHeroSkeleton(key: ValueKey('hero-loading'))
                : _featured.isNotEmpty
                ? FeaturedBanner(
                    key: ValueKey(_refreshToken),
                    items: _featured,
                    height: bannerHeight,
                    bottomInset: overlap + 12,
                  )
                : _anyRowLoaded || catalogs.isEmpty
                ? SizedBox(key: const ValueKey('no-banner'), height: 96 + overlap)
                : Skeleton(key: const ValueKey('banner-loading'), height: bannerHeight, radius: 0),
          ),
          Transform.translate(
            offset: Offset(0, -overlap),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ContinueWatchingRow(),
                if (catalogs.isEmpty)
                  const EmptyState(
                    icon: Icons.view_carousel,
                    message: 'Nenhum catálogo disponível.\nInstale um addon com catálogos (como o Cinemeta) na aba Addons.',
                  ),
                for (final c in catalogs.take(_rowsShown))
                  CatalogRowLoader(
                    key: ValueKey('${c.addonId}/${c.kind}/${c.catalogId}'),
                    catalog: c,
                    refreshToken: _refreshToken,
                    onLoaded: _onRowLoaded,
                  ),
              ],
            ),
          ),
        ],
      );
      // Tamanho mudou (fileira chegou ou sumiu) ou rolou: vê se falta montar mais.
      content = compact
          ? RefreshIndicator(
              edgeOffset: MediaQuery.paddingOf(context).top + 80,
              onRefresh: () async => _refresh(),
              child: list,
            )
          : !Device.isTv
          ? list
          : NotificationListener<ScrollMetricsNotification>(
              onNotification: (n) => _onMetrics(n.metrics),
              child: NotificationListener<ScrollEndNotification>(
                onNotification: (n) => _onMetrics(n.metrics),
                child: list,
              ),
            );
    }

    return Scaffold(
      body: Stack(
        children: [
          RowInset(
            left: _insetOf(context),
            child: AnimatedSwitcher(
              duration: Motion.medium,
              child: _query.isNotEmpty
                  ? _searchView()
                  : KeyedSubtree(key: const ValueKey('home'), child: content),
            ),
          ),
          // Topo: busca centralizada na tela e recarregar no canto direito,
          // na mesma linha. Ganha um fundo só depois de rolar.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: ValueListenableBuilder(
              valueListenable: _scrolled,
              builder: (context, scrolled, child) => AnimatedContainer(
                duration: Motion.medium,
                height: 92 + MediaQuery.paddingOf(context).top,
                padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: scrolled
                        ? [const Color(0xF20B0C10), const Color(0xB30B0C10), const Color(0x000B0C10)]
                        : [const Color(0x590B0C10), const Color(0x000B0C10), const Color(0x000B0C10)],
                  ),
                ),
                child: child,
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Padding(
                    padding: compact
                        ? const EdgeInsets.symmetric(horizontal: 16)
                        : const EdgeInsets.symmetric(horizontal: SideNav.width + 120),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: _SearchPill(
                        controller: _search,
                        onSubmitted: _submit,
                        onChanged: _onTyping,
                        onClear: _clearSearch,
                      ),
                    ),
                  ),
                  // Celular em pé: é só puxar a tela para baixo.
                  if (!compact)
                    Positioned(
                      right: 32,
                      child: _TopIconButton(
                        icon: Icons.refresh_rounded,
                        tooltip: 'Recarregar catálogos',
                        onPressed: catalogs == null ? null : _refresh,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Recuo das fileiras e do texto do destaque: a barra lateral fica por cima
/// (no celular em pé não há barra lateral).
double _insetOf(BuildContext context) => isCompact(context) ? 16 : SideNav.width + 36;

/// Botão redondo translúcido do topo (mesmo estilo da busca).
class _TopIconButton extends StatelessWidget {
  const _TopIconButton({required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.1),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox.square(dimension: 48, child: Icon(icon, color: Colors.white)),
        ),
      ),
    );
  }
}

class _SearchPill extends StatelessWidget {
  const _SearchPill({
    required this.controller,
    required this.onSubmitted,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final ValueChanged<String> onSubmitted;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  /// TV: o campo abriria o teclado só de o foco passar por ele. Então a busca
  /// é um botão, e o texto é digitado numa janela.
  Future<void> _askOnTv(BuildContext context) async {
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Buscar'),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: controller,
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(hintText: 'Filme, série ou link'),
            onSubmitted: (t) => Navigator.pop(context, t),
          ),
        ),
      ),
    );
    if (text != null) onSubmitted(text);
  }

  @override
  Widget build(BuildContext context) {
    if (Device.isTv) {
      return FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white.withValues(alpha: 0.14),
          foregroundColor: Colors.white,
          minimumSize: const Size(280, 48),
        ),
        onPressed: () => _askOnTv(context),
        icon: const Icon(Icons.search_rounded),
        label: Text(controller.text.isEmpty ? 'Buscar' : controller.text),
      );
    }
    return TextField(
      controller: controller,
      onSubmitted: onSubmitted,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: 15),
      decoration: InputDecoration(
        hintText: 'Buscar ou colar link',
        hintStyle: const TextStyle(color: Colors.white60),
        filled: true,
        fillColor: const Color(0xD9262732),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(26),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(26),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
        ),
        prefixIcon: const Padding(
          padding: EdgeInsets.only(left: 18, right: 8),
          child: Icon(Icons.search_rounded),
        ),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(tooltip: 'Limpar', onPressed: onClear, icon: const Icon(Icons.close_rounded)),
      ),
    );
  }
}
