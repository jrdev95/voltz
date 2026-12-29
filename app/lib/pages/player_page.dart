import 'dart:async';

import 'package:flutter/services.dart' show SystemChrome, SystemUiMode;
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show Media, NativePlayer, Player, PlayerConfiguration;
import 'package:media_kit_video/media_kit_video.dart';

import '../player/account_sync.dart';
import '../player/frame_preview.dart';
import '../player/language_pref.dart';
import '../player/tv_freeze.dart';
import '../player/tv_video.dart';
import '../player/next_episode.dart';
import '../player/playback_metrics.dart';
import '../player/skip_times.dart';
import '../player/subtitle_finder.dart';
import '../player/video_prefs.dart';
import '../player/watch_history.dart';
import '../src/rust/api/catalog.dart' as catalog;
import '../src/rust/api/player.dart' as engine;
import '../util/device.dart';
import '../widgets/common.dart';
import '../widgets/loading_logo.dart';
import '../widgets/look_surface.dart';
import '../widgets/player_controls.dart';
import '../util/look.dart';
import '../util/app_error.dart';

/// Toca um stream: torrent (pelo motor do app, com os trackers do Voltz)
/// ou link direto (https).
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.title,
    required this.stream,
    this.backdrop,
    this.logo,
    this.target,
    this.upNext = false,
  });

  final String title;
  final catalog.StreamItem stream;

  /// Episódio seguinte ao que terminou: [stream] é a fonte do anterior, e a
  /// deste é escolhida ao abrir.
  final bool upNext;

  /// Imagem de fundo e logo do título, para a tela de carregamento.
  final String? backdrop;
  final String? logo;

  /// Título/episódio sendo assistido: guarda o progresso no "Continuar
  /// assistindo" e retoma de onde parou. Sem ele (link colado), nada é guardado.
  final WatchTarget? target;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  /// Abrir e fechar no motor, um de cada vez entre todas as telas: os episódios
  /// de uma temporada costumam vir do mesmo torrent, e o fim de um derrubaria o
  /// começo do outro.
  static Future<void> _queue = Future.value();

  static Future<void> _inOrder(Future<void> Function() action) {
    final done = _queue.then((_) => action());
    _queue = done.then((_) {}, onError: (_) {});
    return done;
  }

  static Future<void> _stop(String hash) => _inOrder(
    // Um fechamento preso não pode impedir o próximo vídeo.
    () => engine.stopStream(hash: hash).timeout(const Duration(seconds: 10)),
  );

  // A TV tem pouca memória: o normal seria guardar 32 MB à frente e 32 MB atrás.
  late final Player _player = Player(
    configuration: PlayerConfiguration(bufferSize: Device.isTv ? 24 << 20 : 32 << 20),
  );
  late final VideoController _video = VideoController(_player, configuration: videoOutput());
  final _videoKey = GlobalKey<VideoState>();
  VideoPrefs _prefs = VideoPrefs.load();
  late final PlayerHud _hud = PlayerHud(_prefs);
  PlaybackMetrics? _metrics;
  final _sinceOpen = Stopwatch()..start();
  Timer? _nextErrorTimer;

  late catalog.StreamItem _stream = widget.stream;
  late bool _picking = widget.upNext; // escolhendo a fonte
  bool _nextChecked = false; // já se sabe se há episódio seguinte
  String? _hash; // reprodução no motor (só torrents)
  engine.StreamStatus? _status;
  String? _error;
  bool _opened = false; // o player já recebeu a URL
  bool _closing = false;
  Timer? _poll;

  // Tela de carregamento: some quando o primeiro quadro do vídeo aparece.
  double _progress = 0.03;
  bool _videoShown = false;
  Duration? _resumeAt; // ponto de onde o vídeo continua, até chegar nele
  int _resumeTries = 0;
  final _sinceResumeTry = Stopwatch();
  Duration _lastPosition = Duration.zero; // última na tela, para guardar
  bool _inHistory = false;
  final _subs = <StreamSubscription<Object?>>[];
  Timer? _saveTimer;
  Timer? _decoderTimer;
  Timer? _freezeTimer;
  FreezeWatch? _freeze;
  bool _slowFormatWarned = false;
  bool _reported = false;

  // Botão Home, TV desligada, app fechado pelo sistema: aqui a tela não chega a
  // fechar, então o ponto é guardado ao sair da frente.
  late final _lifecycle = AppLifecycleListener(
    onHide: _saveProgress,
    // De volta de outro app, a saída de vídeo é refeita.
    onShow: () => _videoShown ? _watchDecoder() : null,
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
    _MobileScreen.enter();
    if (Device.isTv) AccountSync.instance.hold(true);
    _start();
    _findNext();
  }

  /// Séries: descobre o próximo episódio (lista do cache do core, sem esperar).
  Future<void> _findNext() async {
    final target = widget.target;
    if (target == null || target.season == null) return;
    try {
      final next = await findNextEpisode(target);
      if (!mounted) return;
      _nextChecked = true;
      _hud.next = next;
    } catch (_) {
      // Sem lista de episódios: só não aparece o botão.
    }
  }

  /// Escolhe a fonte do próximo episódio e troca esta tela pela dele.
  Future<void> _playNext() async {
    final next = _hud.next;
    if (next == null || _hud.nextLoading) return;
    _hud.setNextLoading(true);
    try {
      final stream = await pickStreamFor(next.target, _stream, preferPt: _prefs.preferPtAudio);
      if (!mounted) return;
      if (stream == null) {
        _showNextError('Nenhuma fonte encontrada para ${next.code}.');
        return;
      }
      await _release();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => PlayerPage(
            title: next.playerTitle,
            stream: stream,
            backdrop: widget.backdrop,
            logo: widget.logo,
            target: next.target,
          ),
        ),
      );
    } catch (_) {
      if (mounted) _showNextError('Não foi possível abrir ${next.code}.');
    }
  }

  /// Encerra este vídeo antes de abrir o próximo: guarda o ponto e as medidas,
  /// solta o arquivo e fecha o torrent.
  Future<void> _release() async {
    _saveProgress();
    _closing = true;
    _hud.preview?.close();
    _hud.subtitles?.close();
    _poll?.cancel();
    _saveTimer?.cancel();
    _decoderTimer?.cancel();
    for (final sub in _subs) {
      sub.cancel();
    }
    _reportMetrics();
    try {
      await _player.stop();
      final hash = _hash;
      _hash = null;
      if (hash != null) await _stop(hash);
    } catch (_) {
      // Já estava fechado: o próximo abre do mesmo jeito.
    }
  }

  void _showNextError(String message) {
    _hud.setNextLoading(false, error: message);
    _nextErrorTimer?.cancel();
    _nextErrorTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) _hud.setNextLoading(false);
    });
  }

  /// Legenda em português escolhida sozinha quando o arquivo tiver (libmpv
  /// `slang`); com "PT-BR primeiro" ligado, o áudio também (`alang`): num
  /// lançamento com áudio duplo, já começa dublado.
  Future<void> _configurePlayer() async {
    final platform = _player.platform;
    if (platform is NativePlayer) {
      if (Device.isTv) await platform.setProperty('demuxer-max-back-bytes', '${4 << 20}');
      await platform.setProperty('slang', ptLanguages);
      if (_prefs.preferPtAudio) await platform.setProperty('alang', ptLanguages);
    }
  }

  Future<void> _start() async {
    try {
      await _configurePlayer();
      if (_picking) {
        final target = widget.target!;
        final picked = await pickStreamFor(target, _stream, preferPt: _prefs.preferPtAudio);
        if (!mounted) return;
        if (picked == null) {
          setState(() => _error = 'nenhuma fonte para este episódio');
          return;
        }
        setState(() {
          _stream = picked;
          _picking = false;
        });
      }
      final s = _stream;
      if (s.isTorrent && s.infoHash != null) {
        await _inOrder(() async {
          if (!mounted) return;
          final hash = await engine.startStream(
            infoHash: s.infoHash!,
            fileIdx: s.fileIdx,
            sources: s.sources,
            name: widget.title,
          );
          mounted ? _hash = hash : await engine.stopStream(hash: hash);
        });
        if (!mounted) return;
        _poll = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
        _refresh();
      } else if (s.url != null) {
        _bump(0.4);
        await _openMedia(s.url!);
      } else {
        setState(() => _error = 'Este stream não tem link que o app saiba tocar.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _refresh() async {
    final hash = _hash;
    if (hash == null || _closing) return;
    try {
      final status = await engine.streamStatus(hash: hash);
      if (!mounted || _closing) return;
      // Com o vídeo na tela, só os controles usam estes números.
      _videoShown ? _status = status : setState(() => _status = status);
      _hud.status = status;
      if (status.state == 'connecting') {
        // Até 40%: achar pares e receber a lista de arquivos do torrent.
        final peers = (status.peersLive / 8).clamp(0.0, 1.0);
        _bump(0.05 + (status.peersSeen > 0 ? 0.08 : 0) + 0.27 * peers);
      }
      if (status.state == 'error') {
        _poll?.cancel();
        setState(() => _error = status.error ?? 'falha ao conectar');
      } else if (status.state == 'ready' && !_opened && status.url != null) {
        await _openMedia(status.url!);
      }
    } catch (e) {
      if (mounted && !_closing) setState(() => _error = e.toString());
    }
  }

  /// O carregamento só anda para a frente.
  void _bump(double value) {
    if (value > _progress && mounted) setState(() => _progress = value.clamp(0.0, 1.0));
  }

  /// Abre o vídeo no player e acompanha o buffer até o primeiro quadro.
  Future<void> _openMedia(String url) async {
    setState(() => _opened = true);
    _bump(0.45);
    // O media_kit manda o libmpv copiar o vídeo inteiro para outro arquivo. Um
    // torrent já está no disco: seria uma segunda cópia, gravada o mais rápido que
    // der, e numa TV isso trava a imagem.
    final mpv = _player.platform;
    if (mpv is NativePlayer && (_hash != null || Device.isTv)) {
      await mpv.setProperty('cache-on-disk', 'no');
      if (!mounted || _closing) return;
    }
    final stream = _player.stream;
    _subs.add(
      stream.buffer.listen((buffer) {
        // De 45% a 100%: alguns segundos de vídeo no buffer.
        final ahead = buffer - _player.state.position;
        _bump(0.45 + 0.5 * (ahead.inMilliseconds / 4000).clamp(0.0, 1.0));
      }),
    );
    // Pausou: guarda o ponto exato.
    _subs.add(
      stream.playing.listen((playing) {
        if (!playing) _saveProgress();
      }),
    );
    _subs.add(
      stream.position.listen((pos) {
        if (!_reachedResume(pos)) return;
        if (!_videoShown && pos > Duration.zero && !_player.state.buffering) {
          _metrics?.markFirstFrame();
          setState(() {
            _progress = 1;
            _videoShown = true;
          });
          _findSkips();
          _findSubtitles();
          _watchDecoder();
        }
        if (_videoShown) _lastPosition = pos;
        // Entra no "Continuar assistindo" na hora, sem esperar o próximo salvamento.
        if (!_inHistory && (_metrics?.watched ?? Duration.zero) >= WatchHistory.minWatched) {
          _inHistory = true;
          _saveProgress();
        }
      }),
    );
    _hud.preview = FramePreview(url: url, torrent: _hash, canFetch: _hasSlack);
    _metrics = PlaybackMetrics(_player, _sinceOpen)..attach();
    _hud.metrics = _metrics;
    _resumeAt = _savedPosition();
    // O arquivo já abre no ponto certo: nada do começo é baixado à toa.
    await _player.open(Media(url, start: _resumeAt));
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _saveProgress());
  }

  /// Com alguns segundos já no player, uma prévia não faz o vídeo parar.
  bool _hasSlack() {
    final s = _player.state;
    return !s.buffering &&
        (s.buffer - s.position >= const Duration(seconds: 3) ||
            s.duration - s.buffer < const Duration(seconds: 3));
  }

  /// Legendas de fora do arquivo: as soltas no torrent e as dos addons.
  void _findSubtitles() {
    final target = widget.target;
    if (target == null) return;
    // Catálogos com código próprio: os addons de legenda usam o do IMDb.
    final id = target.videoId.startsWith('tt') || !target.metaId.startsWith('tt')
        ? target.videoId
        : target.season == null
        ? target.metaId
        : '${target.metaId}:${target.season}:${target.episode}';
    final finder = SubtitleFinder(_player, kind: target.kind, id: id, hash: _hash);
    _hud.subtitles = finder;
    finder.start();
  }

  /// Abertura e resumo: os capítulos do arquivo valem mais que as bases, que
  /// podem ter sido marcadas em outra versão do episódio.
  Future<void> _findSkips() async {
    final target = widget.target;
    if (!_prefs.skipIntros || target?.season == null) return;
    final video = _player.state.duration;
    final chapters = skipsFromChapters(await _chapters(), video);
    if (!mounted || _closing) return;
    _hud.skips = chapters;
    if (chapters.length == SkipKind.values.length) return;
    // "tt0903747", ou o começo de "tt0903747:1:1" em catálogos com código próprio.
    final imdb = [
      target!.metaId,
      target.videoId.split(':').first,
    ].firstWhere((id) => id.startsWith('tt'), orElse: () => '');
    final online = await fetchSkips(imdb, target.season ?? 0, target.episode ?? 0, video);
    if (mounted && !_closing) _hud.skips = mergeSkips([chapters, online]);
  }

  Future<List<({String title, double seconds})>> _chapters() async {
    final mpv = _player.platform;
    if (mpv is! NativePlayer) return const [];
    try {
      final count = int.tryParse(await mpv.getProperty('chapter-list/count')) ?? 0;
      return [
        for (var i = 0; i < count && i < 100; i++)
          (
            title: await mpv.getProperty('chapter-list/$i/title'),
            seconds: double.tryParse(await mpv.getProperty('chapter-list/$i/time')) ?? 0,
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// TV: logo que o vídeo começa, e ao voltar de outro app, confere se o
  /// decodificador da TV assumiu. Depois da resposta não pergunta mais: a
  /// pergunta pode segurar a imagem.
  void _watchDecoder() {
    if (!Device.isTv) return;
    _watchFreezes();
    Future<void> check() async {
      try {
        final info = await checkTvDecoder(_player);
        if (!mounted || _closing || info == null) return;
        _decoderTimer?.cancel();
        _hud.decoder = info.label;
        if (!info.hardware && !_slowFormatWarned) {
          _slowFormatWarned = true;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              duration: Duration(seconds: 8),
              content: Text(
                'Esta TV não decodifica este formato, e o vídeo pode travar. '
                'Prefira uma opção em 1080p com H.264 ou HEVC (x265).',
              ),
            ),
          );
        }
      } catch (_) {
        // Player fechando.
      }
    }

    _decoderTimer?.cancel();
    _decoderTimer = Timer.periodic(const Duration(seconds: 3), (_) => check());
  }

  /// TV: os números das travadas, renovados só com os controles na tela.
  void _watchFreezes() {
    if (_freeze != null) return;
    final watch = _freeze = FreezeWatch(_player);
    _freezeTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (!_hud.controlsShown || _closing) return;
      try {
        final text = await watch.report();
        if (mounted && !_closing) _hud.freezes = text;
      } catch (_) {
        // Player fechando.
      }
    });
  }

  /// Onde parou da última vez (se foi depois do começo e antes do fim).
  Duration? _savedPosition() {
    final target = widget.target;
    if (target == null) return null;
    final pos = WatchHistory.instance.resumePosition(target.videoId);
    return pos != null && pos >= WatchHistory.minWatched ? pos : null;
  }

  /// `false` enquanto o vídeo não está no ponto de retomada; a tela de
  /// carregamento fica, e nada é guardado por cima do ponto certo.
  ///
  /// No Android, a saída de vídeo é refeita ao abrir e pode levar o vídeo de
  /// volta para antes: aqui ele é mandado de novo. Se o arquivo não deixa
  /// pular, segue de onde estiver depois de 3 tentativas.
  bool _reachedResume(Duration pos) {
    final at = _resumeAt;
    if (at == null) return true;
    if (pos >= at - const Duration(seconds: 2)) {
      _resumeAt = null;
      return true;
    }
    if (_player.state.buffering || pos <= Duration.zero) return false;
    if (!_sinceResumeTry.isRunning) {
      // Dá um tempo para o próprio player chegar lá.
      _sinceResumeTry.start();
    } else if (_sinceResumeTry.elapsed >= const Duration(seconds: 1)) {
      if (_resumeTries++ >= 3) {
        _resumeAt = null;
        return true;
      }
      _sinceResumeTry.reset();
      _player.seek(at);
    }
    return false;
  }

  void _saveProgress() {
    final target = widget.target;
    if (target == null || !_videoShown || _lastPosition <= Duration.zero) return;
    final stream = _stream;
    final position = _lastPosition;
    final duration = _player.state.duration;
    final watched = _metrics?.watched ?? Duration.zero;
    final next = _hud.next?.target;
    final unknown = target.season != null && !_nextChecked;
    if (unknown && duration > Duration.zero && position >= duration * WatchHistory.finishedAt) {
      _findNext(); // falhou no começo (sem internet?): tenta de novo
    }
    void save() => WatchHistory.instance.record(
      target,
      stream,
      position,
      duration,
      watched: watched,
      next: next,
      nextUnknown: unknown,
    );
    // Fechando a tela, espera ela sair: o Início não pode se redesenhar no meio.
    _closing ? scheduleMicrotask(save) : save();
  }

  /// Manda as métricas para o histórico da fonte (só torrents que tocaram).
  void _reportMetrics() {
    final m = _metrics;
    if (_reported) return;
    _reported = true;
    final infoHash = _stream.infoHash;
    if (m == null || m.ttff == null || !_stream.isTorrent || infoHash == null) return;
    engine.reportPlayback(
      infoHash: infoHash,
      ttffMs: m.ttff!.inMilliseconds,
      watchedMs: m.watched.inMilliseconds,
      stalls: m.stalls,
      stallMs: m.stallTime.inMilliseconds,
      seekAvgMs: m.seekAverage?.inMilliseconds ?? -1,
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _MobileScreen.leave();
    // Trocando de episódio, `_release` já guardou.
    if (!_closing) {
      _closing = true;
      _saveProgress();
    }
    _reportMetrics();
    _metrics?.dispose();
    _saveTimer?.cancel();
    _freezeTimer?.cancel();
    _freeze?.dispose();
    _decoderTimer?.cancel();
    for (final sub in _subs) {
      sub.cancel();
    }
    _poll?.cancel();
    _nextErrorTimer?.cancel();
    _hud.preview?.close();
    _hud.subtitles?.close();
    _hud.dispose();
    _player.dispose();
    final hash = _hash;
    // Para o torrent e apaga o que foi baixado (sem esperar a tela fechar).
    if (hash != null) _stop(hash).ignore();
    if (Device.isTv) AccountSync.instance.hold(false);
    AccountSync.instance.soon();
    super.dispose();
  }

  // `pop` direto: o Voltar da TV (que antes fecha painel e botões) é outro caminho.
  void _back() => Navigator.of(context).pop();

  /// Guarda e aplica as preferências (a tela cheia já aplicou na cópia dela).
  void _applyPrefs(VideoPrefs prefs) {
    _prefs = prefs;
    _hud.prefs = prefs;
    _videoKey.currentState?.update(fit: prefs.fit, subtitleViewConfiguration: prefs.subtitles);
    // Grava a legenda; o aspecto é só deste vídeo (o próximo abre em Original).
    prefs.copyWith(aspect: VideoAspect.original).save();
  }

  /// Série: "Nome da série" em cima e "T1E3 · Título" embaixo.
  (String, String?) get _titles {
    final t = widget.target;
    if (t != null && t.season != null && t.episode != null) {
      final ep = 'T${t.season}E${t.episode}';
      return (t.name, t.episodeTitle == null ? ep : '$ep · ${t.episodeTitle}');
    }
    return (widget.title, null);
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: _ErrorView(message: _error!, onBack: _back),
      );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // O vídeo já fica embaixo enquanto carrega; a tela de carregamento
          // some com fade quando o primeiro quadro aparece.
          if (_opened) _videoView(),
          IgnorePointer(
            ignoring: _videoShown,
            child: AnimatedOpacity(
              opacity: _videoShown ? 0 : 1,
              duration: Motion.slow,
              curve: Motion.curve,
              child: _LoadingView(
                title: widget.title,
                logoTitle: widget.target?.name ?? widget.title,
                logo: widget.logo,
                backdrop: widget.backdrop,
                status: _status,
                picking: _picking,
                opened: _opened,
                progress: _progress,
                onBack: _back,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _videoView() {
    final (title, subtitle) = _titles;
    return Video(
      key: _videoKey,
      controller: _video,
      fit: _prefs.fit,
      subtitleViewConfiguration: _prefs.subtitles,
      // Controles próprios; o mesmo construtor serve para a tela cheia.
      controls: (state) {
        final controls = PlayerControls(
          videoState: state,
          player: _player,
          hud: _hud,
          title: title,
          subtitle: subtitle,
          logoTitle: widget.target?.name ?? widget.title,
          logo: widget.logo,
          onBack: _back,
          onPrefs: _applyPrefs,
          onPlayNext: _playNext,
        );
        // Celular: alguns visuais usam as cores da capa nos controles.
        return !Device.isPhone
            ? controls
            : CoverTheme(url: widget.target?.poster ?? widget.backdrop, backdrop: false, child: controls);
      },
    );
  }
}

/// Tela de carregamento: fundo do título escurecido, logo no centro
/// pulsando e ganhando cor conforme carrega, e o andamento real do motor.
class _LoadingView extends StatelessWidget {
  const _LoadingView({
    required this.title,
    required this.logoTitle,
    required this.logo,
    required this.backdrop,
    required this.status,
    required this.picking,
    required this.opened,
    required this.progress,
    required this.onBack,
  });

  final String title;
  final String logoTitle;
  final String? logo;
  final String? backdrop;
  final engine.StreamStatus? status;
  final bool picking;
  final bool opened;
  final double progress;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = status;
    final message = picking
        ? 'Escolhendo a fonte…'
        : opened
        ? 'Carregando o vídeo…'
        : s == null
        ? 'Iniciando o motor…'
        : s.peersSeen == 0
        ? 'Procurando pares…'
        : s.peersLive == 0
        ? 'Conectando aos pares…'
        : 'Recebendo informações do torrent…';
    final details = s == null
        ? null
        : '${s.peersSeen} encontrados  ·  ${s.peersLive} conectados  ·  ${s.seeders} seeders'
              '${opened ? '  ·  ${s.downSpeed.toStringAsFixed(1)} MiB/s' : ''}';
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (backdrop != null)
            Opacity(
              opacity: 0.3,
              child: NetImage(url: backdrop, icon: Icons.image),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(radius: 1.1, colors: [Color(0x33000000), Color(0xCC000000)]),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LoadingLogo(title: logoTitle, logo: logo, progress: progress),
                  const SizedBox(height: 36),
                  AnimatedSwitcher(
                    duration: Motion.medium,
                    child: Text(
                      message,
                      key: ValueKey(message),
                      style: theme.textTheme.titleMedium?.copyWith(color: Colors.white70),
                    ),
                  ),
                  if (details != null) ...[
                    const SizedBox(height: 6),
                    Text(details, style: theme.textTheme.labelMedium?.copyWith(color: Colors.white38)),
                  ],
                ],
              ),
            ),
          ),
          // Topo: voltar e título, como no player.
          Positioned(
            top: 18,
            left: 18,
            right: 18,
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Cancelar',
                  onPressed: onBack,
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          // Barra fina de progresso embaixo.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: progress),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) => LinearProgressIndicator(
                value: v,
                minHeight: 3,
                color: Look.of(context).accent,
                backgroundColor: Colors.white10,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onBack});

  final String message;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final e = AppError.from(message);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 56, color: theme.colorScheme.error),
            const SizedBox(height: 16),
            Text(
              'Falha ao tocar · erro ${e.code}',
              style: theme.textTheme.headlineSmall?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              e.hint == null ? e.message : '${e.message}\n${e.hint}',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(color: Colors.white70),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              autofocus: true,
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back_rounded),
              label: const Text('Voltar'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Android: deitado e sem as barras do sistema enquanto houver player aberto.
/// Conta as telas porque, no próximo episódio, a nova abre antes de a
/// anterior fechar.
abstract final class _MobileScreen {
  static int _open = 0;

  static void enter() {
    if (!Device.isAndroid || _open++ > 0) return;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (Device.isPhone) Device.setLandscape(true);
  }

  static void leave() {
    if (!Device.isAndroid || --_open > 0) return;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    if (Device.isPhone) Device.setLandscape(false);
  }
}
