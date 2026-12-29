import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../src/rust/api/catalog.dart' as api;
import '../src/rust/api/sources.dart' as sources;
import '../player/language_pref.dart';
import '../player/video_prefs.dart';
import '../player/next_episode.dart';
import '../player/watch_history.dart';
import '../util/time.dart';
import '../widgets/common.dart';
import '../widgets/desk_rows.dart';
import '../widgets/focus_tile.dart';
import '../widgets/panel.dart';
import '../widgets/pressable.dart';
import '../widgets/side_nav.dart' show accent;
import '../widgets/smooth_scroll.dart';
import '../widgets/watched_badge.dart';
import '../util/app_error.dart';
import '../util/device.dart';
import '../util/look.dart';
import '../util/stream_facts.dart';
import '../widgets/look_shapes.dart';
import '../widgets/look_surface.dart';
import '../util/tv.dart';
import 'player_page.dart';
import '../util/fonts.dart';

part 'detail_desktop.dart';
part 'detail_look.dart';
part 'detail_mobile.dart';

/// Página do título. Na TV e no celular deitado: fundo em tela cheia, logo,
/// informações e botões à esquerda; à direita, um painel com episódios
/// (séries) ou fontes. O celular em pé e o computador têm layouts próprios.
class DetailPage extends StatefulWidget {
  const DetailPage({
    super.key,
    required this.kind,
    required this.id,
    required this.name,
    this.poster,
    this.preview,
    this.heroTag,
    this.behindPlayer = false,
  });

  final String kind;
  final String id;
  final String name;

  /// Capa já conhecida (da fileira).
  final String? poster;

  /// O item da fileira: fundo, sinopse, ano e nota aparecem na hora, enquanto
  /// a página completa (gêneros, elenco, episódios) carrega.
  final api.MetaItem? preview;

  /// Mantido por compatibilidade com quem abre a página; o layout novo usa o
  /// logo no lugar da capa, então não há animação de capa.
  final String? heroTag;

  /// Aberta junto com um vídeo que fica por cima (vindo do "Continuar
  /// assistindo"): é para cá que o Voltar do player leva.
  final bool behindPlayer;

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  api.MetaDetail? _meta;
  String? _metaError;

  int? _season; // temporada selecionada (séries)
  api.Episode? _episode; // episódio aberto no painel (séries)
  String _episodeQuery = '';

  // TV: o foco começa no botão principal, entra nas fontes quando elas chegam
  // e volta para o episódio ao sair delas.
  final _primaryNode = FocusNode();
  final _streamNode = FocusNode();
  final _episodeNode = FocusNode();
  final _streamsArea = FocusNode(canRequestFocus: false, skipTraversal: true);
  String? _lastEpisode;

  // Caminho das setas entre as duas colunas. Pela posição na tela, elas caíam
  // num episódio qualquer, o que estivesse na altura do botão.
  final _headNode = FocusNode(); // escolha da temporada
  final _headArea = FocusNode(canRequestFocus: false, skipTraversal: true);
  final _firstNode = FocusNode(); // primeiro episódio
  final _episodesScroll = ScrollController();
  FocusNode? _leftFrom; // item da lista de onde se saiu para a esquerda

  static bool _isPress(KeyEvent e, LogicalKeyboardKey k) => e is! KeyUpEvent && e.logicalKey == k;

  /// Volta ao item de onde saiu, ou ao último episódio aberto, ou ao primeiro.
  bool _enterList() {
    for (final n in [_leftFrom, _episode == null ? _episodeNode : _streamNode]) {
      if (n?.parent == null) continue;
      n!.requestFocus();
      return true;
    }
    if (_episode != null || !_episodesScroll.hasClients) return false;
    for (final p in _episodesScroll.positions) {
      p.jumpTo(0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _firstNode.parent != null) _firstNode.requestFocus();
    });
    WidgetsBinding.instance.scheduleFrame();
    return true;
  }

  /// Botões da esquerda: ▲ vai para o topo do painel (temporadas ou filtros) e
  /// ▶, depois do último botão, entra na lista.
  KeyEventResult _onInfoKey(FocusNode node, KeyEvent e) {
    final now = FocusManager.instance.primaryFocus;
    if (now == null) return KeyEventResult.ignored;
    if (_isPress(e, LogicalKeyboardKey.arrowUp)) {
      if (node.traversalDescendants.any((n) => n.rect.bottom <= now.rect.top)) return KeyEventResult.ignored;
      final head = _headNode.parent != null ? _headNode : _headArea.traversalDescendants.firstOrNull;
      head?.requestFocus();
      return KeyEventResult.handled;
    }
    if (_isPress(e, LogicalKeyboardKey.arrowRight)) {
      if (node.traversalDescendants.any((n) => n.rect.left >= now.rect.right)) return KeyEventResult.ignored;
      return _enterList() ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _onHeadKey(FocusNode node, KeyEvent e) {
    if (!_isPress(e, LogicalKeyboardKey.arrowDown)) return KeyEventResult.ignored;
    final now = FocusManager.instance.primaryFocus;
    // Filtros em duas linhas: desce primeiro para a segunda.
    if (now == null || node.traversalDescendants.any((n) => n.rect.top >= now.rect.bottom)) {
      return KeyEventResult.ignored;
    }
    return _enterList() ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  KeyEventResult _onListKey(FocusNode node, KeyEvent e) {
    if (!_isPress(e, LogicalKeyboardKey.arrowLeft) || !_primaryNode.canRequestFocus) {
      return KeyEventResult.ignored;
    }
    _leftFrom = FocusManager.instance.primaryFocus;
    _primaryNode.requestFocus();
    return KeyEventResult.handled;
  }

  /// Em volta de cada área, só na TV.
  Widget _tvArea(FocusOnKeyEventCallback onKey, Widget child, {FocusNode? node}) => !Device.isTv
      ? child
      : Focus(focusNode: node, canRequestFocus: false, skipTraversal: true, onKeyEvent: onKey, child: child);

  void _settleFocus() {
    if (!Device.isTv || _covered) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Sem pai = o item não está na tela agora.
      if (_episode != null) {
        if (_streamNode.parent != null) _streamNode.requestFocus();
      } else if (FocusScope.of(context).focusedChild == null) {
        _primaryNode.requestFocus();
      }
    });
  }

  List<api.StreamGroup>? _streams;
  String? _streamsError;
  bool _loadingStreams = false;
  int _streamsRequest = 0; // descarta respostas de pedidos antigos
  String? _streamsFor; // id do vídeo cujos streams já foram pedidos
  String? _addonFilter; // null = todos os addons

  // Seleção inteligente: nota de cada torrent (por infoHash como veio do addon).
  Map<String, sources.SourceRank>? _ranks;
  bool _ranking = false;
  bool _sortBest = true; // "Melhores primeiro" x "Ordem do addon"
  bool _preferPt = VideoPrefs.load().preferPtAudio; // dublado / PT-BR no topo

  /// Avisa o painel de fontes do celular, que é outra rota e não se redesenha
  /// com o `setState` desta página.
  final _changes = ValueNotifier(0);
  bool _sheetOpen = false;

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _changes.value++;
  }

  @override
  void dispose() {
    WatchHistory.instance.removeListener(_onHistory);
    _changes.dispose();
    _primaryNode.dispose();
    _streamNode.dispose();
    _episodeNode.dispose();
    _streamsArea.dispose();
    _headNode.dispose();
    _headArea.dispose();
    _firstNode.dispose();
    _episodesScroll.dispose();
    super.dispose();
  }

  void _setPreferPt(bool v) {
    setState(() => _preferPt = v);
    VideoPrefs.load().copyWith(preferPtAudio: v).save();
  }

  @override
  void initState() {
    super.initState();
    WatchHistory.instance.addListener(_onHistory);
    _loadMeta();
    // Filme com id do IMDb: os streams não dependem da página completa.
    if (!widget.behindPlayer && widget.kind == 'movie' && widget.id.startsWith('tt')) {
      _loadStreams(widget.id);
    }
  }

  // Com um vídeo por cima, a página espera: não disputa a internet com ele nem
  // puxa o foco do controle.
  late bool _covered = widget.behindPlayer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (!current || !_covered) return;
    _covered = false;
    _loadMovieStreams();
    if (_meta != null) _settleFocus();
  }

  void _loadMovieStreams() {
    final meta = _meta;
    if (!_covered && meta != null && meta.videos.isEmpty && _streamsFor != meta.id) _loadStreams(meta.id);
  }

  WatchEntry? get _started {
    final id = _meta?.id ?? widget.id;
    for (final e in WatchHistory.instance.entries) {
      if (e.target.metaId == id) return e;
    }
    return null;
  }

  String? _historySeen;

  /// O histórico avisa a cada 5 s de vídeo; a página só se refaz se mudou algo
  /// que ela mostra (o episódio em andamento ou um ✓).
  void _onHistory() {
    final e = _started;
    final now = '${e?.target.videoId}/${e?.upNext}/${WatchHistory.instance.watchedCount}';
    if (now == _historySeen || !mounted) return;
    _historySeen = now;
    setState(() {});
  }

  bool get _isSeries => (_meta?.videos.isNotEmpty ?? false);

  Future<void> _loadMeta() async {
    try {
      final meta = await api.meta(kind: widget.kind, id: widget.id);
      if (!mounted) return;
      setState(() {
        _meta = meta;
        if (meta.videos.isNotEmpty) {
          // Começa na temporada que a pessoa está vendo, ou na primeira "normal"
          // (a 0 costuma ser especiais).
          final seasons = _seasonsOf(meta);
          final t = _started?.target;
          _lastEpisode = t?.videoId;
          _season = seasons.contains(t?.season)
              ? t!.season
              : _seasonToWatch(meta) ?? seasons.firstWhere((s) => s > 0, orElse: () => seasons.first);
        }
      });
      _loadMovieStreams();
      if (_episode == null) _settleFocus();
    } catch (e) {
      if (mounted) setState(() => _metaError = e.toString());
    }
  }

  Future<void> _loadStreams(String videoId) async {
    final request = ++_streamsRequest;
    _streamsFor = videoId;
    setState(() {
      _loadingStreams = true;
      _streams = null;
      _streamsError = null;
      _addonFilter = null;
      _ranks = null;
      _ranking = false;
    });
    try {
      final groups = await api.streams(kind: widget.kind, id: videoId);
      if (!mounted || request != _streamsRequest) return;
      setState(() => _streams = groups);
      _rankStreams(groups, request);
    } catch (e) {
      if (!mounted || request != _streamsRequest) return;
      setState(() => _streamsError = e.toString());
    } finally {
      if (mounted && request == _streamsRequest) {
        setState(() => _loadingStreams = false);
        _settleFocus();
      }
    }
  }

  /// Verifica os torrents nos trackers e no histórico (até ~3 s); a lista já
  /// aparece antes, e a ordem muda quando as notas chegam.
  Future<void> _rankStreams(List<api.StreamGroup> groups, int request) async {
    final torrents = <api.StreamItem>[];
    final seen = <String>{};
    for (final s in groups.expand((g) => g.streams)) {
      final h = s.infoHash;
      if (s.isTorrent && h != null && seen.add(h)) torrents.add(s);
    }
    if (torrents.isEmpty) return;
    setState(() => _ranking = true);
    try {
      final result = await sources.rankSources(
        items: [
          for (final s in torrents)
            sources.SourceInput(
              infoHash: s.infoHash!,
              sources: s.sources,
              text: '${s.name ?? ''}\n${s.description ?? ''}',
            ),
        ],
      );
      if (!mounted || request != _streamsRequest) return;
      // A ordem muda: quem estava na lista volta para a melhor fonte.
      if (_streamsArea.hasFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _streamNode.parent != null) _streamNode.requestFocus();
        });
      }
      setState(() => _ranks = {for (var i = 0; i < torrents.length; i++) torrents[i].infoHash!: result[i]});
    } catch (_) {
      // Sem nota, fica a ordem do addon.
    } finally {
      if (mounted && request == _streamsRequest) setState(() => _ranking = false);
    }
  }

  sources.SourceRank? _rankOf(api.StreamItem s) => s.infoHash == null ? null : _ranks?[s.infoHash];

  /// Todos os streams (do filtro atual), do melhor para o pior. Links diretos
  /// (sem torrent) ficam no topo: não dependem de pares.
  List<(api.StreamGroup, api.StreamItem)> _bestOrder(List<api.StreamGroup> groups) {
    final all = <(api.StreamGroup, api.StreamItem, int)>[];
    var i = 0;
    for (final g in groups) {
      for (final s in g.streams) {
        all.add((g, s, i++));
      }
    }
    double key(api.StreamItem s) {
      if (!s.isTorrent) return double.infinity;
      return _rankOf(s)?.score ?? double.negativeInfinity;
    }

    // Com "PT-BR primeiro": dublados / áudio em português na frente, depois
    // os que talvez tenham (bandeira, pode ser só legenda), depois o resto —
    // cada grupo pela nota. Fonte sem seeders não sobe por ser dublada.
    int tier(api.StreamItem s) {
      if (!_preferPt || _rankOf(s)?.verdict == 'sem seeders') return 0;
      return switch (ptAudioOfStream(s)) {
        PtAudio.yes => 2,
        PtAudio.maybe => 1,
        PtAudio.no => 0,
      };
    }

    all.sort((a, b) {
      final t = tier(b.$2).compareTo(tier(a.$2));
      if (t != 0) return t;
      final c = key(b.$2).compareTo(key(a.$2));
      return c != 0 ? c : a.$3.compareTo(b.$3); // empate: ordem do addon
    });
    return [for (final e in all) (e.$1, e.$2)];
  }

  void _openEpisode(api.Episode ep) {
    _leftFrom = null;
    _lastEpisode = ep.id;
    setState(() => _episode = ep);
    _loadStreams(ep.id);
    if (isCompact(context)) _openSourcesSheet();
  }

  void _selectSeason(int season) => setState(() => _season = season);

  // Computador: o painel das fontes. Em séries, ele abre com o episódio.
  bool _drawer = false;

  void _openDrawer() => setState(() => _drawer = true);

  void _closeDrawer() {
    if (_episode != null) _closeEpisode();
    if (_drawer) setState(() => _drawer = false);
  }

  void _setEpisodeQuery(String v) => setState(() => _episodeQuery = v);
  void _setAddonFilter(String? id) => setState(() => _addonFilter = id);
  void _toggleSort() => setState(() => _sortBest = !_sortBest);

  /// De onde o painel das fontes tira as cores da capa ([_LookDetail]).
  BuildContext? _themed;

  /// Celular em pé: as fontes sobem num painel, com a melhor a um toque.
  Future<void> _openSourcesSheet() async {
    if (_sheetOpen) return;
    _sheetOpen = true;
    final themed = _themed;
    final context = themed != null && themed.mounted ? themed : this.context;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Look.of(context).isVoltz ? const Color(0xFF1C1C1C) : Look.of(context).sheet,
      builder: (context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.86,
        child: ListenableBuilder(
          listenable: _changes,
          builder: (context, _) {
            final best = _bestStream;
            return Column(
              children: [
                Expanded(child: _streamsPanel()),
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.paddingOf(context).bottom),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      textStyle: appText(size: 15, weight: FontWeight.w700),
                    ),
                    onPressed: best == null ? null : () => _play(best),
                    icon: const Icon(Icons.play_arrow_rounded, size: 26),
                    label: const Text('Assistir a melhor opção'),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    _sheetOpen = false;
    if (mounted && _episode != null) _closeEpisode();
  }

  /// A primeira da ordem "Melhores" (dublado primeiro, se ligado, e a nota).
  api.StreamItem? get _bestStream {
    final all = _bestOrder(_streams ?? const []);
    return all.isEmpty ? null : all.first.$2;
  }

  /// Volta ao que estava em andamento, na mesma fonte (ou abre o próximo episódio).
  void _resume(WatchEntry e) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerPage(
          title: e.playerTitle,
          stream: e.stream,
          backdrop: e.target.background,
          logo: e.target.logo,
          target: e.target,
          upNext: e.upNext,
        ),
      ),
    );
  }

  void _closeEpisode() {
    _streamsRequest++; // ignora a resposta pendente
    setState(() {
      _episode = null;
      _streams = null;
      _streamsError = null;
      _loadingStreams = false;
      _streamsFor = null;
    });
    if (Device.isTv) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _episodeNode.parent != null) _episodeNode.requestFocus();
      });
    }
  }

  /// A temporada do primeiro episódio depois do último visto.
  static int? _seasonToWatch(api.MetaDetail meta) {
    final eps = meta.videos.where((v) => (v.season ?? 0) > 0).toList();
    final last = eps.lastIndexWhere((v) => WatchHistory.instance.isWatched(v.id));
    if (last < 0) return null;
    return eps[last + 1 < eps.length ? last + 1 : last].season;
  }

  static List<int> _seasonsOf(api.MetaDetail meta) {
    final set = <int>{for (final v in meta.videos) v.season ?? 0};
    return set.toList()..sort();
  }

  /// Abre o player. Em séries, o título leva temporada e episódio.
  void _play(api.StreamItem stream) {
    final name = _meta?.name ?? widget.name;
    final ep = _episode;
    final title = _isSeries && ep != null ? '$name · T${ep.season ?? 0}E${ep.episode ?? 0}' : name;
    final background = _meta?.background ?? widget.preview?.background;
    final target = WatchTarget(
      kind: widget.kind,
      metaId: _meta?.id ?? widget.id,
      videoId: _isSeries && ep != null ? ep.id : (_meta?.id ?? widget.id),
      name: name,
      poster: _meta?.poster ?? widget.poster,
      background: background,
      logo: _meta?.logo,
      season: _isSeries ? ep?.season : null,
      episode: _isSeries ? ep?.episode : null,
      episodeTitle: _isSeries ? ep?.title : null,
    );
    // Ao voltar do vídeo, a pessoa quer a página, não a lista de fontes.
    if (_sheetOpen) Navigator.of(context).pop();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            PlayerPage(title: title, stream: stream, backdrop: background, logo: _meta?.logo, target: target),
      ),
    );
  }

  /// O episódio do botão principal: o que vem depois do último visto da
  /// temporada aberta, ou o primeiro dela.
  api.Episode? get _primaryEpisode {
    final eps = _meta!.videos.where((v) => (v.season ?? 0) == _season).toList();
    final next = eps.lastIndexWhere((v) => WatchHistory.instance.isWatched(v.id)) + 1;
    return next < eps.length ? eps[next] : eps.firstOrNull;
  }

  /// Botão principal: filme toca o primeiro stream (os addons ordenam do melhor
  /// para o pior); série abre o primeiro episódio da temporada no painel.
  VoidCallback? get _primaryAction {
    if (_isSeries) {
      final ep = _primaryEpisode;
      return ep == null ? null : () => _openEpisode(ep);
    }
    final best = _bestStream;
    return best == null ? null : () => _play(best);
  }

  String get _primaryLabel {
    final ep = _isSeries ? _primaryEpisode : null;
    return ep == null ? 'Assistir' : 'Assistir T${ep.season ?? 0}E${ep.episode ?? 0}';
  }

  /// Botão direito, toque longo ou segurar OK num episódio. O menu abre em [at],
  /// ou no cartão dono de [card].
  Future<void> _episodeMenu(api.Episode ep, BuildContext card, [Offset? at]) async {
    final history = WatchHistory.instance;
    bool seen(api.Episode v) => history.isWatched(v.id);
    final season = _meta!.videos.where((v) => (v.season ?? 0) == (ep.season ?? 0)).toList();
    // Até aqui, contando as temporadas anteriores. Especiais ficam de fora.
    final special = (ep.season ?? 0) == 0;
    final upTo = [
      for (final v in _meta!.videos.take(_meta!.videos.indexWhere((v) => v.id == ep.id) + 1))
        if (((v.season ?? 0) == 0) == special) v,
    ];
    final all = season.every(seen);
    final pick = await showOptions<String>(
      card,
      at: at,
      title: 'T${ep.season ?? 0}E${ep.episode ?? 0} · ${ep.title ?? 'Episódio ${ep.episode ?? ''}'}',
      options: [
        seen(ep)
            ? const AppOption('off', 'Desmarcar como visto', icon: Icons.remove_done_rounded)
            : const AppOption('on', 'Marcar como visto', icon: Icons.check_rounded),
        if (upTo.length > 1 && !upTo.every(seen))
          const AppOption('upTo', 'Marcar todos até aqui', icon: Icons.done_all_rounded),
        if (season.length > 1)
          all
              ? const AppOption('seasonOff', 'Desmarcar a temporada', icon: Icons.layers_clear_rounded)
              : const AppOption('season', 'Marcar a temporada toda', icon: Icons.layers_rounded),
      ],
    );
    if (pick == null || !mounted) return;
    final ids = switch (pick) {
      'on' || 'off' => [ep.id],
      'upTo' => [for (final v in upTo) v.id],
      _ => [for (final v in season) v.id],
    };
    history.setWatched(ids, pick != 'off' && pick != 'seasonOff');
    setState(() {});
    final started = _started;
    if (started == null ||
        !history.isWatched(started.target.videoId) ||
        !ids.contains(started.target.videoId)) {
      return;
    }
    // O que estava em andamento foi marcado: segue para o próximo não visto.
    try {
      var next = await findNextEpisode(started.target);
      while (next != null && history.isWatched(next.target.videoId)) {
        next = await findNextEpisode(next.target);
      }
      history.advance(started, next?.target);
      if (mounted) setState(() {});
    } catch (_) {
      // Sem a lista de episódios: fica como estava.
    }
  }

  Future<void> _openTrailer(String ytId) async {
    var ok = false;
    try {
      ok = await launchUrl(
        Uri.parse('https://www.youtube.com/watch?v=$ytId'),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // TV sem YouTube nem navegador.
    }
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Não foi possível abrir o trailer.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isCompact(context)) return Look.of(context).isVoltz ? _MobileDetail(this) : _LookDetail(this);
    if (isWide(context)) return _DesktopDetail(this);
    final meta = _meta;
    final background = meta?.background ?? widget.preview?.background;
    // Com um episódio aberto, o botão é das fontes dele.
    final started = _episode == null ? _started : null;
    return PopScope(
      // TV: com um episódio aberto, Voltar leva à lista de episódios.
      canPop: !Device.isTv || _episode == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeEpisode();
      },
      child: Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) {
            // TVs têm ~960 de largura: também usam as duas colunas.
            final wide = constraints.maxWidth >= 900;
            final compact = constraints.maxWidth < 640;
            final safe = MediaQuery.paddingOf(context);
            final info = _InfoColumn(
              name: meta?.name ?? widget.name,
              logo: meta?.logo,
              preview: widget.preview,
              meta: meta,
              error: _metaError,
              primaryNode: _primaryNode,
              primaryLabel: started == null ? _primaryLabel : started.resumeLabel,
              onPrimary: started != null
                  ? () => _resume(started)
                  : meta == null && !_loadingStreams
                  ? null
                  : _primaryAction,
              primaryBusy: started == null && !_isSeries && _loadingStreams,
              onTrailer: meta?.trailerYtId == null ? null : () => _openTrailer(meta!.trailerYtId!),
              episode: _episode,
            );
            final panel = _SidePanel(
              child: _isSeries && _episode == null ? _episodesPanel(meta!) : _streamsPanel(),
            );
            return Stack(
              fit: StackFit.expand,
              children: [
                _Backdrop(url: background),
                if (wide)
                  Row(
                    children: [
                      Expanded(child: _tvArea(_onInfoKey, info)),
                      SizedBox(
                        width: constraints.maxWidth >= 1100 ? 420 : 370,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            0,
                            Device.isTv ? 24 : 72,
                            Device.isTv ? 32 : 20,
                            Device.isTv ? 24 : 20,
                          ),
                          child: panel,
                        ),
                      ),
                    ],
                  )
                else
                  ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      info,
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          compact ? 12 : 20,
                          0,
                          compact ? 12 : 20,
                          24 + safe.bottom,
                        ),
                        child: SizedBox(
                          height: (constraints.maxHeight * 0.85).clamp(320.0, 760.0),
                          child: panel,
                        ),
                      ),
                    ],
                  ),
                // TV: o controle já tem Voltar.
                if (!Device.isTv)
                  Positioned(
                    top: 14 + safe.top,
                    left: 14 + safe.left,
                    child: IconButton.filledTonal(
                      tooltip: 'Voltar',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _pickSeason(List<int> seasons, String Function(int) name) async {
    final picked = await showOptions<int>(
      context,
      title: 'Temporada',
      options: [for (final s in seasons) AppOption(s, name(s), selected: s == _season)],
    );
    if (picked != null && mounted) setState(() => _season = picked);
  }

  // ---------- Painel: episódios ----------

  Widget _episodesPanel(api.MetaDetail meta) {
    final theme = Theme.of(context);
    final seasons = _seasonsOf(meta);
    final index = seasons.indexOf(_season ?? seasons.first);
    final q = _episodeQuery.trim().toLowerCase();
    final episodes = meta.videos
        .where((v) => (v.season ?? 0) == _season)
        .where((v) => q.isEmpty || (v.title ?? '').toLowerCase().contains(q) || '${v.episode}' == q)
        .toList();
    String seasonName(int s) => s == 0 ? 'Especiais' : 'Temporada $s';

    final list = ListView.builder(
      controller: Device.isTv ? _episodesScroll : null,
      // Guarda a rolagem: ao voltar das fontes, a lista está onde estava.
      key: PageStorageKey('$_season/$q'),
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      itemCount: episodes.length,
      itemBuilder: (context, i) => _EpisodeRow(
        episode: episodes[i],
        focusNode: !Device.isTv
            ? null
            : episodes[i].id == _lastEpisode
            ? _episodeNode
            : i == 0
            ? _firstNode
            : null,
        onTap: () => _openEpisode(episodes[i]),
        onMenu: (card, at) => _episodeMenu(episodes[i], card, at),
      ),
    );
    return Column(
      children: [
        _tvArea(
          _onHeadKey,
          node: _headArea,
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Row(
              children: [
                IconButton.filledTonal(
                  tooltip: 'Temporada anterior',
                  onPressed: index > 0 ? () => setState(() => _season = seasons[index - 1]) : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Device.isTv
                      ? FocusTile(
                          focusNode: _headNode,
                          color: Colors.white.withValues(alpha: 0.08),
                          radius: 22,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          onTap: () => _pickSeason(seasons, seasonName),
                          builder: (context, _) => Row(
                            children: [
                              Expanded(
                                child: Text(
                                  seasonName(_season ?? seasons.first),
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                              const Icon(Icons.arrow_drop_down_rounded),
                            ],
                          ),
                        )
                      : PopupMenuButton<int>(
                          tooltip: 'Escolher temporada',
                          onSelected: (s) => setState(() => _season = s),
                          itemBuilder: (_) => [
                            for (final s in seasons) PopupMenuItem(value: s, child: Text(seasonName(s))),
                          ],
                          child: Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    seasonName(_season ?? seasons.first),
                                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ),
                                const Icon(Icons.arrow_drop_down_rounded),
                              ],
                            ),
                          ),
                        ),
                ),
                const SizedBox(width: 6),
                IconButton.filledTonal(
                  tooltip: 'Próxima temporada',
                  onPressed: index >= 0 && index < seasons.length - 1
                      ? () => setState(() => _season = seasons[index + 1])
                      : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
        ),
        // TV: o teclado abriria só de o controle passar pelo campo.
        if (!Device.isTv)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: TextField(
              onChanged: (v) => setState(() => _episodeQuery = v),
              decoration: InputDecoration(
                hintText: 'Pesquisar episódios',
                suffixIcon: const Icon(Icons.search_rounded, size: 20),
                isDense: true,
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.06),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(22),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
        Expanded(
          child: _tvArea(
            _onListKey,
            Device.isTv ? list : AnimatedSwitcher(duration: Motion.medium, child: list),
          ),
        ),
      ],
    );
  }

  // ---------- Painel: streams ----------

  Widget _streamsPanel() {
    final theme = Theme.of(context);
    final ep = _episode;
    Widget body;
    if (_metaError != null && _streamsFor == null) {
      body = Padding(
        padding: const EdgeInsets.all(12),
        child: FailureCard(error: _metaError!),
      );
    } else if (_loadingStreams || (_streams == null && _streamsError == null)) {
      body = ListView(
        padding: const EdgeInsets.all(12),
        children: const [
          Skeleton(height: 74),
          SizedBox(height: 8),
          Skeleton(height: 74),
          SizedBox(height: 8),
          Skeleton(height: 74),
        ],
      );
    } else if (_streamsError != null) {
      body = Padding(
        padding: const EdgeInsets.all(12),
        child: FailureCard(error: _streamsError!),
      );
    } else if (_streams!.isEmpty) {
      body = const EmptyState(
        icon: Icons.extension_off_rounded,
        message: 'Nenhum addon de streams instalado para este conteúdo.\nInstale um na aba Addons.',
      );
    } else {
      final groups = _streams!.where((g) => _addonFilter == null || g.addonId == _addonFilter).toList();
      final first = groups.expand((g) => g.error == null ? g.streams : const <api.StreamItem>[]).firstOrNull;
      final flat = _sortBest && (_ranks != null || _preferPt);
      body = flat
          ? ListView(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              children: [
                for (final (i, (g, s)) in _bestOrder(groups).indexed)
                  _StreamRow(
                    stream: s,
                    focusNode: Device.isTv && i == 0 ? _streamNode : null,
                    addonName: g.addonName,
                    rank: _rankOf(s),
                    ranking: _ranking,
                    onPlay: () => _play(s),
                  ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              children: [
                for (final g in groups) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 16, 8, 6),
                    child: Text(
                      g.addonName.toUpperCase(),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  if (g.error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      child: Text(
                        AppError.from(g.error!).line,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    )
                  else if (g.streams.isEmpty)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(8, 0, 8, 8),
                      child: Text('Nenhum stream encontrado.'),
                    )
                  else
                    for (final s in g.streams)
                      _StreamRow(
                        stream: s,
                        focusNode: Device.isTv && identical(s, first) ? _streamNode : null,
                        rank: _rankOf(s),
                        ranking: _ranking,
                        onPlay: () => _play(s),
                      ),
                ],
              ],
            );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 12, 6),
          child: Row(
            children: [
              if (ep != null && !isCompact(context) && !Device.isTv)
                IconButton(
                  tooltip: 'Voltar aos episódios',
                  onPressed: _closeEpisode,
                  icon: const Icon(Icons.arrow_back_rounded),
                )
              else
                const SizedBox(width: 8),
              Expanded(
                child: Text(
                  ep == null
                      ? (isCompact(context) ? 'Fontes' : 'Streams')
                      : 'T${ep.season ?? 0}E${ep.episode ?? 0} · ${ep.title ?? 'Episódio ${ep.episode ?? ''}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        if ((_streams?.isNotEmpty ?? false))
          _tvArea(
            _onHeadKey,
            node: _headArea,
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
              child: LayoutBuilder(
                builder: (context, c) {
                  final toggles = [
                    _PtToggle(on: _preferPt, onChanged: _setPreferPt),
                    const SizedBox(width: 8),
                    _SortToggle(
                      best: _sortBest,
                      busy: _ranking,
                      onChanged: (v) => setState(() => _sortBest = v),
                    ),
                  ];
                  // Filtro por addon (só quando há mais de um com resultado).
                  final filter = _streams!.length > 1 ? _addonFilterButton(theme) : null;
                  // Painel estreito (celular, TV): o filtro ganha uma linha só dele.
                  if (c.maxWidth < 380 && filter != null) {
                    return Column(
                      children: [
                        filter,
                        const SizedBox(height: 8),
                        Row(mainAxisAlignment: MainAxisAlignment.end, children: toggles),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      if (filter != null) Expanded(child: filter) else const Spacer(),
                      const SizedBox(width: 8),
                      ...toggles,
                    ],
                  );
                },
              ),
            ),
          ),
        Expanded(
          // TV: sem a troca suave, que deixaria a mesma fonte duas vezes na tela.
          child: Device.isTv
              ? Focus(focusNode: _streamsArea, onKeyEvent: _onListKey, child: body)
              : AnimatedSwitcher(
                  duration: Motion.medium,
                  child: KeyedSubtree(
                    key: ValueKey(
                      '${ep?.id}/$_loadingStreams/${_streams?.length}/$_streamsError/$_addonFilter/$_sortBest/${_ranks != null}/$_preferPt',
                    ),
                    child: body,
                  ),
                ),
        ),
      ],
    );
  }

  Widget _addonFilterButton(ThemeData theme) {
    final box = Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _addonFilter == null
                  ? 'Todos'
                  : _streams!.firstWhere((g) => g.addonId == _addonFilter).addonName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
          const Icon(Icons.arrow_drop_down_rounded),
        ],
      ),
    );
    if (isCompact(context) || Device.isTv) {
      return FocusTile(
        radius: 22,
        padding: EdgeInsets.zero,
        onTap: () async {
          final pick = await showOptions<String>(
            context,
            title: 'Fontes de qual addon?',
            options: [
              AppOption('', 'Todos', selected: _addonFilter == null),
              for (final g in _streams!)
                AppOption(
                  g.addonId,
                  '${g.addonName} (${g.streams.length})',
                  selected: g.addonId == _addonFilter,
                ),
            ],
          );
          if (pick != null && mounted) setState(() => _addonFilter = pick.isEmpty ? null : pick);
        },
        builder: (_, _) => box,
      );
    }
    // '' = todos: o menu trata `null` como "cancelou" e não avisaria a escolha.
    return PopupMenuButton<String>(
      tooltip: 'Filtrar por addon',
      onSelected: (v) => setState(() => _addonFilter = v.isEmpty ? null : v),
      itemBuilder: (_) => [
        const PopupMenuItem(value: '', child: Text('Todos')),
        for (final g in _streams!)
          PopupMenuItem(value: g.addonId, child: Text('${g.addonName} (${g.streams.length})')),
      ],
      child: box,
    );
  }
}

/// Liga/desliga "dublado / PT-BR primeiro".
class _PtToggle extends StatelessWidget {
  const _PtToggle({required this.on, required this.onChanged});

  final bool on;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: on
          ? 'Dublados e com áudio em português no topo. Toque para desligar.'
          : 'Toque para pôr os dublados e com áudio em português no topo.',
      child: FocusTile(
        radius: 22,
        padding: EdgeInsets.zero,
        onTap: () => onChanged(!on),
        builder: (context, c) => Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            color: c.focused
                ? Colors.transparent
                : on
                ? const Color(0xFF1F9D55).withValues(alpha: 0.28)
                : Colors.white.withValues(alpha: 0.08),
            border: Border.all(
              color: on ? const Color(0xFF3DDC84).withValues(alpha: 0.5) : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(on ? Icons.record_voice_over_rounded : Icons.voice_over_off_rounded, size: 18),
              const SizedBox(width: 6),
              const Text('PT-BR', style: TextStyle(fontWeight: FontWeight.w800)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Selo de áudio em português no stream.
class _PtBadge extends StatelessWidget {
  const _PtBadge({required this.level});

  final PtAudio level;

  @override
  Widget build(BuildContext context) {
    final yes = level == PtAudio.yes;
    const green = Color(0xFF3DDC84);
    return Tooltip(
      message: yes
          ? 'O lançamento indica áudio em português (dublado, nacional, PT-BR ou áudio duplo com português).'
          : 'Português aparece na lista de idiomas, mas pode ser só legenda.',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          color: yes ? green.withValues(alpha: 0.18) : Colors.white.withValues(alpha: 0.08),
          border: Border.all(color: yes ? green.withValues(alpha: 0.5) : Colors.white24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              yes ? Icons.record_voice_over_rounded : Icons.subtitles_outlined,
              size: 13,
              color: yes ? green : Colors.white60,
            ),
            const SizedBox(width: 5),
            Text(
              yes ? 'ÁUDIO PT-BR' : 'PT TALVEZ SÓ LEGENDA',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
                color: yes ? green : Colors.white60,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Melhores primeiro" (pela verificação) ou a ordem que o addon mandou.
class _SortToggle extends StatelessWidget {
  const _SortToggle({required this.best, required this.busy, required this.onChanged});

  final bool best;
  final bool busy;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: best
          ? 'Ordenado pela disponibilidade real (trackers + histórico). Toque para a ordem do addon.'
          : 'Ordem do addon. Toque para ordenar pelos melhores.',
      child: FocusTile(
        radius: 22,
        padding: EdgeInsets.zero,
        onTap: () => onChanged(!best),
        builder: (context, c) => Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            color: c.focused
                ? Colors.transparent
                : best
                ? Colors.white.withValues(alpha: 0.16)
                : Colors.white.withValues(alpha: 0.08),
            border: Border.all(color: best ? Colors.white.withValues(alpha: 0.3) : Colors.transparent),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2))
              else
                Icon(best ? Icons.auto_awesome_rounded : Icons.format_list_numbered_rounded, size: 18),
              const SizedBox(width: 8),
              Text(
                busy ? 'Verificando…' : (best ? 'Melhores' : 'Do addon'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fundo em tela cheia: imagem à direita, escurecendo para a esquerda e para baixo.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedOpacity(
          opacity: url == null ? 0 : 1,
          duration: Motion.slow,
          child: NetImage(url: url, alignment: Alignment.topCenter, icon: Icons.image),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [bg, bg.withValues(alpha: 0.85), bg.withValues(alpha: 0.15), bg.withValues(alpha: 0.5)],
              stops: const [0, 0.32, 0.62, 1],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [bg.withValues(alpha: 0.35), Colors.transparent, bg],
              stops: const [0, 0.45, 1],
            ),
          ),
        ),
      ],
    );
  }
}

/// Coluna da esquerda: logo, ano/duração/nota, sinopse, gêneros, elenco e botões.
class _InfoColumn extends StatelessWidget {
  const _InfoColumn({
    required this.name,
    required this.logo,
    required this.preview,
    required this.meta,
    required this.error,
    required this.primaryNode,
    required this.primaryLabel,
    required this.onPrimary,
    required this.primaryBusy,
    required this.onTrailer,
    required this.episode,
  });

  final String name;
  final String? logo;
  final api.MetaItem? preview;
  final api.MetaDetail? meta;
  final String? error;
  final FocusNode primaryNode;
  final String primaryLabel;
  final VoidCallback? onPrimary;
  final bool primaryBusy;
  final VoidCallback? onTrailer;

  /// Episódio aberto: a coluna mostra o episódio no lugar da série.
  final api.Episode? episode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = meta;
    final ep = episode;
    final p = preview;
    final releaseInfo = m?.releaseInfo ?? p?.releaseInfo;
    final rating = m?.imdbRating ?? p?.imdbRating;
    final description = m?.description ?? p?.description;
    final titleText = Text(
      name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.displayMedium?.copyWith(fontWeight: FontWeight.w900, height: 1.05),
    );

    return LayoutBuilder(
      builder: (context, c) {
        // Altura livre: a página toda rola (celular). Senão, logo em cima e
        // informações embaixo; se não couber (TV, janela baixa), rola.
        final bounded = c.maxHeight.isFinite;
        final compact = c.maxWidth < 640;
        final short = bounded && c.maxHeight < 660;
        final column = Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Logo do título (ou o nome, se não houver logo).
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: compact ? 280 : 460,
                maxHeight: short || compact ? 96 : 150,
              ),
              child: logo == null
                  ? titleText
                  : Image.network(
                      logo!,
                      fit: BoxFit.contain,
                      alignment: Alignment.centerLeft,
                      errorBuilder: (_, _, _) => titleText,
                    ),
            ),
            SizedBox(height: bounded ? 20 : (compact ? 150 : 200)),
            AnimatedSwitcher(
              duration: Motion.medium,
              switchInCurve: Motion.curve,
              child: ep != null
                  ? _EpisodeInfo(key: ValueKey(ep.id), episode: ep, runtime: m?.runtime, onTrailer: onTrailer)
                  : _seriesInfo(theme, m, releaseInfo, rating, description),
            ),
          ],
        );
        final padding = compact
            ? EdgeInsets.fromLTRB(20, 84 + MediaQuery.paddingOf(context).top, 20, 24)
            : short
            ? const EdgeInsets.fromLTRB(44, 68, 28, 24)
            : const EdgeInsets.fromLTRB(56, 80, 32, 40);
        if (!bounded) return Padding(padding: padding, child: column);
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: c.maxHeight),
            child: Padding(padding: padding, child: column),
          ),
        );
      },
    );
  }

  Widget _seriesInfo(
    ThemeData theme,
    api.MetaDetail? m,
    String? releaseInfo,
    String? rating,
    String? description,
  ) {
    return ConstrainedBox(
      key: const ValueKey('series'),
      constraints: const BoxConstraints(maxWidth: 620),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 28,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (releaseInfo != null && releaseInfo.isNotEmpty)
                Text(releaseInfo, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              if (m?.runtime != null)
                Text(m!.runtime!, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              if (rating != null && rating != 'N/A')
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(rating, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5C518),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'IMDb',
                        style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 13),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          if (description != null) ...[
            const SizedBox(height: 16),
            Text(
              description,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge?.copyWith(
                height: 1.5,
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ),
          ],
          if (error != null) ...[
            const SizedBox(height: 16),
            Text(
              'Falha ao carregar: ${AppError.from(error!).line}',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          AnimatedSize(
            duration: Motion.medium,
            curve: Motion.curve,
            alignment: Alignment.topLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (m != null && m.genres.isNotEmpty) _ChipLine(label: 'GÊNEROS', values: m.genres),
                if (m != null && m.cast.isNotEmpty)
                  _ChipLine(label: 'ELENCO', values: m.cast.take(4).toList()),
              ],
            ),
          ),
          const SizedBox(height: 28),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _PrimaryButton(node: primaryNode, label: primaryLabel, busy: primaryBusy, onPressed: onPrimary),
              if (onTrailer != null)
                _PillButton(icon: Icons.movie_creation_outlined, label: 'Trailer', onPressed: onTrailer!),
            ],
          ),
        ],
      ),
    );
  }
}

/// Coluna da esquerda com um episódio aberto: miniatura, título, data,
/// duração e sinopse do episódio.
class _EpisodeInfo extends StatelessWidget {
  const _EpisodeInfo({super.key, required this.episode, required this.runtime, required this.onTrailer});

  final api.Episode episode;
  final String? runtime;
  final VoidCallback? onTrailer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ep = episode;
    final bold = theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 620),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 300,
            height: 168,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: NetImage(url: ep.thumbnail, icon: Icons.tv_rounded),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            ep.title ?? 'Episódio ${ep.episode ?? ''}',
            style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 28,
            runSpacing: 8,
            children: [
              Text('T${ep.season ?? 0} E${ep.episode ?? 0}', style: bold),
              if (ep.released != null) Text(formatDatePt(ep.released!), style: bold),
              if (runtime != null) Text(runtime!, style: bold),
            ],
          ),
          if (ep.overview != null) ...[
            const SizedBox(height: 16),
            Text(
              ep.overview!,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge?.copyWith(
                height: 1.5,
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ),
          ],
          if (onTrailer != null) ...[
            const SizedBox(height: 28),
            _PillButton(icon: Icons.movie_creation_outlined, label: 'Trailer', onPressed: onTrailer!),
          ],
        ],
      ),
    );
  }
}

class _ChipLine extends StatelessWidget {
  const _ChipLine({required this.label, required this.values});

  final String label;
  final List<String> values;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ),
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final v in values)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(v, style: theme.textTheme.labelLarge),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.node,
    required this.label,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final FocusNode node;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      focusNode: node,
      style: FilledButton.styleFrom(
        minimumSize: Size(0, Device.isTv ? 48 : 54),
        padding: const EdgeInsets.symmetric(horizontal: 28),
        textStyle: appText(size: 16, weight: FontWeight.w700),
      ),
      onPressed: onPressed,
      icon: busy
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
            )
          : const Icon(Icons.play_arrow_rounded, size: 26),
      label: Text(label),
    );
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonalIcon(
      style: FilledButton.styleFrom(
        // Na TV, as cores vêm do tema: em foco, branco.
        backgroundColor: Device.isTv ? null : Colors.white.withValues(alpha: 0.1),
        foregroundColor: Device.isTv ? null : Colors.white,
        minimumSize: const Size(0, 54),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        textStyle: appText(size: 15, weight: FontWeight.w600),
      ),
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label),
    );
  }
}

/// Painel à direita.
class _SidePanel extends StatelessWidget {
  const _SidePanel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PanelSurface(radius: 22, child: child);
  }
}

/// Abre as opções do episódio, no ponto clicado ou no próprio cartão.
typedef _EpisodeMenu = void Function(BuildContext card, Offset? at);

class _EpisodeRow extends StatefulWidget {
  const _EpisodeRow({required this.episode, required this.onTap, required this.onMenu, this.focusNode});

  final FocusNode? focusNode;

  final api.Episode episode;
  final VoidCallback onTap;
  final _EpisodeMenu onMenu;

  @override
  State<_EpisodeRow> createState() => _EpisodeRowState();
}

class _EpisodeRowState extends State<_EpisodeRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ep = widget.episode;
    return Pressable(
      focusNode: widget.focusNode,
      onHighlight: (v) => setState(() => _hover = v),
      onLongPress: () => widget.onMenu(context, null),
      onTap: widget.onTap,
      child: AnimatedContainer(
        foregroundDecoration: tvRing(_hover, 14),
        duration: Motion.fast,
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: _hover ? Colors.white.withValues(alpha: Device.isTv ? 0.2 : 0.07) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 132,
              height: 74,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    NetImage(url: ep.thumbnail, icon: Icons.tv_rounded),
                    AnimatedOpacity(
                      opacity: _hover ? 1 : 0,
                      duration: Motion.fast,
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.4),
                        child: const Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 34),
                      ),
                    ),
                    WatchedBadge(ep.id),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${ep.episode ?? '?'}. ${ep.title ?? 'Episódio ${ep.episode ?? ''}'}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (ep.released != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      formatDatePt(ep.released!),
                      style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StreamRow extends StatefulWidget {
  const _StreamRow({
    required this.stream,
    required this.onPlay,
    this.rank,
    this.ranking = false,
    this.addonName,
    this.focusNode,
  });

  final FocusNode? focusNode;
  final api.StreamItem stream;
  final VoidCallback onPlay;

  /// Resultado da verificação (torrents).
  final sources.SourceRank? rank;

  /// Verificação em andamento.
  final bool ranking;

  /// Mostrado quando a lista mistura addons (modo "Melhores").
  final String? addonName;

  @override
  State<_StreamRow> createState() => _StreamRowState();
}

class _StreamRowState extends State<_StreamRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = widget.stream;
    return Pressable(
      focusNode: widget.focusNode,
      onHighlight: (v) => setState(() => _hover = v),
      onTap: widget.onPlay,
      child: AnimatedContainer(
        foregroundDecoration: tvRing(_hover, 14),
        duration: Motion.fast,
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: _hover ? (Device.isTv ? 0.2 : 0.1) : 0.04),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _hover ? Colors.white.withValues(alpha: 0.2) : Colors.transparent),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.addonName != null)
                    Text(
                      widget.addonName!.toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                  Text(
                    s.name ?? (s.isTorrent ? 'Torrent' : 'Link'),
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  if (ptAudioOfStream(s) != PtAudio.no) ...[
                    const SizedBox(height: 6),
                    _PtBadge(level: ptAudioOfStream(s)),
                  ],
                  if (s.isTorrent) ...[
                    const SizedBox(height: 6),
                    _Availability(rank: widget.rank, ranking: widget.ranking),
                  ],
                  if (s.description != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      s.description!,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            AnimatedScale(
              scale: _hover ? 1.12 : 1,
              duration: Motion.fast,
              child: Icon(
                Icons.play_circle_fill_rounded,
                size: 34,
                color: _hover ? Colors.white : Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Linha de disponibilidade de um torrent: bolinha colorida, veredito e o que
/// foi medido ("230 seeders agora · 4,2 MiB/s da última vez").
class _Availability extends StatelessWidget {
  const _Availability({required this.rank, required this.ranking});

  final sources.SourceRank? rank;
  final bool ranking;

  static Color colorFor(String verdict) => switch (verdict) {
    'excelente' => const Color(0xFF3DDC84),
    'boa' => const Color(0xFF9BD860),
    'fraca' => const Color(0xFFFFB74D),
    'sem seeders' => const Color(0xFFFF6B6B),
    _ => Colors.white38,
  };

  static String _mibs(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = rank;
    if (r == null) {
      return Text(
        ranking ? 'verificando nos trackers…' : 'não verificada',
        style: theme.textTheme.labelSmall?.copyWith(color: Colors.white38),
      );
    }
    final color = colorFor(r.verdict);
    final parts = <String>[
      if (r.seeders >= 0)
        '${r.seeders} ${r.seeders == 1 ? 'seeder' : 'seeders'} agora'
      else if (r.announced >= 0)
        '👤 ${r.announced} ${r.announced == 1 ? 'anunciado' : 'anunciados'}',
      if (r.seeders >= 0 && r.leechers > 0) '${r.leechers} baixando',
      if (r.pastSpeedMibs != null) '${_mibs(r.pastSpeedMibs!)} MiB/s da última vez',
      if (r.pastSpeedMibs == null && r.pastFailures > 0 && r.pastSessions == 0) 'falhou antes',
      if (r.pastStallRatio != null && r.pastStallRatio! >= 0.02) 'travou antes',
    ];
    final tip = [
      if (r.seeders >= 0)
        r.trackersKnown == 1
            ? '1 tracker conhece este torrent'
            : '${r.trackersKnown} trackers conhecem este torrent',
      if (r.latencyMs >= 0) 'resposta mais rápida: ${r.latencyMs} ms',
      if (r.announced >= 0) 'o addon anuncia ${r.announced} ${r.announced == 1 ? 'seeder' : 'seeders'}',
      if (r.pastSessions > 0) 'tocado ${r.pastSessions}x ${Device.here}',
      if (r.pastTtffMs != null)
        'começou a tocar em ${(r.pastTtffMs!.toInt() / 1000).toStringAsFixed(1)} s em média',
      if (r.pastStallRatio != null)
        r.pastStallRatio! < 0.005
            ? 'não travou'
            : 'ficou travado ${(r.pastStallRatio! * 100).toStringAsFixed(1)}% do tempo',
      if (r.pastWaitMs != null)
        'começou em ${(r.pastWaitMs!.toInt() / 1000).toStringAsFixed(1)} s da última vez',
    ].join('\n');
    return Tooltip(
      message: tip.isEmpty ? 'Sem dados medidos' : tip,
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              boxShadow: [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 6)],
            ),
          ),
          const SizedBox(width: 6),
          Text(
            r.verdict[0].toUpperCase() + r.verdict.substring(1),
            style: theme.textTheme.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w800),
          ),
          if (parts.isNotEmpty) ...[
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '· ${parts.join(' · ')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(color: Colors.white70),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
