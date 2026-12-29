import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show NativePlayer, Player, SubtitleTrack;
import 'package:media_kit_video/media_kit_video.dart' show VideoState;

import '../player/frame_preview.dart';
import '../player/next_episode.dart';
import '../player/playback_metrics.dart';
import '../player/skip_times.dart';
import '../player/subtitle_finder.dart';
import '../player/subtitle_order.dart';
import '../player/tracks.dart';
import '../player/video_prefs.dart';
import '../src/rust/api/player.dart' as engine;
import '../util/device.dart';
import '../util/tv.dart';
import 'common.dart';
import 'focus_tile.dart';
import 'loading_logo.dart';
import 'pressable.dart';
import '../util/look.dart';
import 'look_shapes.dart';
import 'look_surface.dart';
import '../util/fonts.dart';

part 'player_look.dart';
part 'player_touch.dart';

/// Estado que a página do player compartilha com os controles. Os controles
/// também aparecem na tela cheia (outra rota), então leem daqui em vez de
/// depender de rebuild da página.
/// Mouse e teclado: botões simples numa linha só e menus pequenos.
final bool _desktop = !Device.isAndroid;

/// Cada botão abre só o seu menu, do tamanho do conteúdo. No celular deitado, que
/// é baixo, e na TV, os menus são abas de um painel.
final bool _smallMenus = _desktop || Device.isLarge;

class PlayerHud extends ChangeNotifier {
  PlayerHud(this._prefs);

  engine.StreamStatus? _status;
  NextEpisode? _next;
  bool _nextLoading = false;
  String? _nextError;
  VideoPrefs _prefs;
  PlaybackMetrics? _metrics;

  /// Métricas da sessão (existe depois que a mídia abre).
  PlaybackMetrics? get metrics => _metrics;

  set metrics(PlaybackMetrics? v) {
    _metrics = v;
    notifyListeners();
  }

  /// TV: formato e quem decodifica o vídeo.
  String? get decoder => _decoder;
  String? _decoder;

  set decoder(String? v) {
    if (v == _decoder) return;
    _decoder = v;
    notifyListeners();
  }

  /// Legendas de fora do arquivo.
  SubtitleFinder? get subtitles => _subtitles;
  SubtitleFinder? _subtitles;

  set subtitles(SubtitleFinder? v) {
    _subtitles = v;
    notifyListeners();
  }

  /// Os controles estão na tela (o diagnóstico da TV só trabalha com eles).
  bool controlsShown = false;

  /// TV: por que a imagem parou, se parou.
  String? get freezes => _freezes;
  String? _freezes;

  set freezes(String? v) {
    if (v == _freezes) return;
    _freezes = v;
    notifyListeners();
  }

  /// Resumo e abertura deste episódio, quando se sabe onde ficam.
  List<SkipTime> get skips => _skips;
  List<SkipTime> _skips = const [];

  set skips(List<SkipTime> v) {
    _skips = v;
    notifyListeners();
  }

  /// Imagens da barra de tempo (existe depois que a mídia abre).
  FramePreview? get preview => _preview;
  FramePreview? _preview;

  set preview(FramePreview? v) {
    _preview = v;
    notifyListeners();
  }

  engine.StreamStatus? get status => _status;
  NextEpisode? get next => _next;
  bool get nextLoading => _nextLoading;
  String? get nextError => _nextError;
  VideoPrefs get prefs => _prefs;

  set status(engine.StreamStatus? v) {
    _status = v;
    notifyListeners();
  }

  set next(NextEpisode? v) {
    _next = v;
    notifyListeners();
  }

  void setNextLoading(bool loading, {String? error}) {
    _nextLoading = loading;
    _nextError = error;
    notifyListeners();
  }

  set prefs(VideoPrefs v) {
    _prefs = v;
    notifyListeners();
  }
}

enum _Panel { audio, subtitles, style, screen }

/// Controles do player: faixas em degradê em cima e embaixo que somem com o
/// mouse parado, barra de tempo com o que já carregou e prévia do tempo,
/// ±10 s, volume, próximo episódio, painel lateral (áudio, legendas, estilo
/// da legenda e aspecto) e atalhos de teclado.
class PlayerControls extends StatefulWidget {
  const PlayerControls({
    super.key,
    required this.videoState,
    required this.player,
    required this.hud,
    required this.title,
    this.subtitle,
    required this.logoTitle,
    this.logo,
    required this.onBack,
    required this.onPrefs,
    required this.onPlayNext,
  });

  final VideoState videoState;
  final Player player;
  final PlayerHud hud;
  final String title;
  final String? subtitle;

  /// Nome (e imagem) do título, que pulsa quando o vídeo para para carregar.
  final String logoTitle;
  final String? logo;

  final VoidCallback onBack;
  final ValueChanged<VideoPrefs> onPrefs;

  /// Toca o próximo episódio (a página escolhe a fonte e troca de tela).
  final VoidCallback onPlayNext;

  @override
  State<PlayerControls> createState() => _PlayerControlsState();
}

class _PlayerControlsState extends State<PlayerControls> {
  static final _hideAfter = Duration(seconds: Device.isTv ? 5 : 3);
  static const _nextCardAt = Duration(seconds: 40);
  static const _countdownFrom = 10;

  /// Quanto o botão de pular fica sozinho na tela; depois, só com os controles
  /// (na TV, ▲ mostra e já para nele), até o trecho acabar.
  static const _skipAlone = Duration(seconds: 10);

  // Com o foco aqui, as teclas comandam o vídeo; num botão, navegam entre eles.
  // Fora da navegação por setas: ocupa a tela toda, e do play a seta para o lado
  // acharia este "botão" gigante antes dos de áudio e legenda.
  final _focus = FocusNode(skipTraversal: true);
  final _playFocus = FocusNode();
  final _panelFocus = FocusScopeNode();
  final _tabNodes = {for (final p in _Panel.values) p: FocusNode()};
  final _nextFocus = FocusNode();
  final _skipFocus = FocusNode();
  final _subs = <StreamSubscription<Object?>>[];
  Timer? _hideTimer;
  bool _visible = true;
  _Panel? _panel;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _buffer = Duration.zero;
  bool _playing = false;
  bool _buffering = true;

  // Parado para carregar há um instante: mostra o logo. Paradas curtas (avançar
  // 10 s, por exemplo) não chegam aqui, para nada piscar.
  bool _stalled = false;
  Timer? _stallTimer;

  void _checkStall() {
    if (!_buffering || !_playing) {
      _stallTimer?.cancel();
      _stallTimer = null;
      _stalled = false;
    } else {
      _stallTimer ??= Timer(const Duration(milliseconds: 400), () => setState(() => _stalled = true));
    }
  }

  double _volume = 100;
  double _volumeBeforeMute = 100;

  // Animação de toque no centro (play/pause/±10).
  IconData? _feedback;
  double _feedbackSide = 0; // celular: -1 esquerda, 1 direita
  int _feedbackId = 0;

  /// Atraso da legenda (ms): positivo = legenda aparece depois. Começa em 0
  /// em todo vídeo.
  int _subDelayMs = 0;

  // Cartão do próximo episódio.
  bool _nextDismissed = false;
  int? _countdown;
  Timer? _countdownTimer;

  // Botão de pular resumo ou abertura.
  SkipTime? _skip; // o trecho em que o vídeo está
  Duration _skipSince = Duration.zero; // onde entrou nele
  bool _skipFresh = false; // acabou de entrar: aparece mesmo sem os controles

  // Escolhendo um ponto na barra de tempo, com a prévia na tela.
  bool _previewing = false;

  // TV: ponto escolhido com ◀ ▶; o vídeo só vai para lá quando elas param.
  Duration? _scrub;
  Timer? _scrubTimer;

  TapDownDetails? _doubleTap; // onde e com o quê foi o duplo toque

  Player get _p => widget.player;

  @override
  void initState() {
    super.initState();
    final st = _p.state;
    _position = st.position;
    _duration = st.duration;
    _buffer = st.buffer;
    _playing = st.playing;
    _buffering = st.buffering;
    _checkStall();
    _volume = st.volume;
    final s = _p.stream;
    _subs
      ..add(
        s.position.listen((v) {
          _onTime(_position, v, () => _position = v);
          _checkNextCard();
          _checkSkip();
        }),
      )
      ..add(s.duration.listen((v) => setState(() => _duration = v)))
      ..add(s.buffer.listen((v) => _onTime(_buffer, v, () => _buffer = v)))
      ..add(
        s.playing.listen((v) {
          setState(() => _playing = v);
          _checkStall();
          _wake();
        }),
      )
      ..add(
        s.buffering.listen((v) {
          setState(() => _buffering = v);
          _checkStall();
        }),
      )
      ..add(s.volume.listen((v) => setState(() => _volume = v)))
      ..add(s.tracks.listen((_) => setState(() {})))
      ..add(s.track.listen((_) => setState(() {})))
      ..add(
        s.completed.listen((done) {
          if (done && widget.hud.next != null && !_nextDismissed && _isTop) _playNext();
        }),
      );
    widget.hud.addListener(_onHud);
    // O foco entrou ou saiu dos botões: muda o destaque da barra de tempo e o
    // que o Voltar faz.
    _focus.addListener(_onHud);
    _wake();
  }

  @override
  void dispose() {
    for (final sub in _subs) {
      sub.cancel();
    }
    widget.hud.removeListener(_onHud);
    _hideTimer?.cancel();
    _countdownTimer?.cancel();
    _stallTimer?.cancel();
    _scrubTimer?.cancel();
    _focus.dispose();
    _playFocus.dispose();
    _panelFocus.dispose();
    for (final n in _tabNodes.values) {
      n.dispose();
    }
    _nextFocus.dispose();
    _skipFocus.dispose();
    super.dispose();
  }

  void _onHud() {
    if (mounted) setState(() {});
  }

  /// Posição e buffer chegam dezenas de vezes por segundo. Só redesenha
  /// com os controles à vista, e no máximo duas vezes por segundo.
  void _onTime(Duration before, Duration now, VoidCallback apply) {
    apply();
    final shown = _visible || !_playing || _panel != null;
    if (shown && before.inMilliseconds ~/ 500 != now.inMilliseconds ~/ 500) setState(() {});
  }

  /// Mostra os controles e agenda o sumiço (só tocando e sem painel aberto).
  void _wake() {
    _hideTimer?.cancel();
    if (!_visible) setState(() => _visible = true);
    _hideTimer = Timer(_hideAfter, () {
      if (!mounted || !_playing || _panel != null) return;
      if (_previewing) return _wake(); // o mouse ou o dedo ainda está na barra
      setState(() => _visible = false);
      // O botão em foco some junto: as teclas voltam a comandar o vídeo.
      if (_countdown == null &&
          _focus.hasFocus &&
          !_focus.hasPrimaryFocus &&
          !(_skipFresh && _skipFocus.hasFocus)) {
        _focus.requestFocus();
      }
    });
  }

  void _flash(IconData icon, {double side = 0}) => setState(() {
    _feedback = icon;
    _feedbackSide = side;
    _feedbackId++;
  });

  void _togglePlay() {
    _p.playOrPause();
    // No celular o botão do meio já mostra o que aconteceu.
    if (!Device.isPhone) _flash(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded);
    _wake();
  }

  void _seekBy(int seconds) {
    var target = _position + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (_duration > Duration.zero && target > _duration) target = _duration;
    _seekTo(target);
    _flash(
      seconds < 0 ? Icons.replay_10_rounded : Icons.forward_10_rounded,
      side: Device.isPhone ? seconds.sign * 0.7 : 0,
    );
  }

  /// ◀ ▶ com o foco no vídeo. Na TV, andam pela barra com a prévia.
  void _arrowSeek(int seconds) {
    if (!Device.isTv || _duration <= Duration.zero) return _seekBy(seconds);
    var target = (_scrub ?? _position) + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (target > _duration) target = _duration;
    setState(() => _scrub = target);
    _wake();
    _scrubTimer?.cancel();
    _scrubTimer = Timer(const Duration(milliseconds: 900), _endScrub);
  }

  /// Vai para o ponto escolhido, ou desiste dele.
  void _endScrub({bool cancel = false}) {
    _scrubTimer?.cancel();
    final target = _scrub;
    if (target == null || !mounted) return;
    setState(() {
      _scrub = null;
      // A barra já fica no ponto novo, sem voltar ao antigo por um instante.
      if (!cancel) _position = target;
    });
    cancel ? _wake() : _seekTo(target);
  }

  void _seekTo(Duration target) {
    widget.hud.metrics?.onSeekRequested(target);
    _p.seek(target);
    _wake();
  }

  void _setVolume(double v) {
    _p.setVolume(v.clamp(0, 100));
    _wake();
  }

  void _toggleMute() {
    if (_volume > 0) {
      _volumeBeforeMute = _volume;
      _setVolume(0);
    } else {
      _setVolume(_volumeBeforeMute > 0 ? _volumeBeforeMute : 100);
    }
  }

  Future<void> _toggleFullscreen() async {
    await widget.videoState.toggleFullscreen();
  }

  void _openPanel(_Panel panel) {
    // Na aparência da legenda, o botão Legendas também fecha.
    if (_panel == panel || _smallMenus && _panel == _Panel.style && panel == _Panel.subtitles) {
      return _closePanel();
    }
    final viaKeys = !_focus.hasPrimaryFocus;
    setState(() => _panel = panel);
    _wake();
    // Aberto pelo teclado/controle: o foco entra no painel.
    if (viaKeys) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _panel == null) return;
        _smallMenus ? _panelFocus.nextFocus() : _tabNodes[_panel]!.requestFocus();
      });
    }
  }

  void _closePanel() {
    final hadFocus = _panelFocus.hasFocus;
    setState(() => _panel = null);
    if (hadFocus) (Device.isTv ? _playFocus : _focus).requestFocus();
    _wake();
  }

  /// Botão Voltar do Android: fecha o painel, depois esconde os botões e só
  /// então sai do vídeo.
  void _onSystemBack() {
    if (_scrub != null) {
      _endScrub(cancel: true);
    } else if (_panel != null) {
      _closePanel();
    } else {
      _focus.requestFocus();
      setState(() => _visible = false);
    }
  }

  /// Ajusta o atraso da legenda no mpv (`sub-delay`, em segundos).
  void _setSubDelay(int ms) {
    final v = ms.clamp(-10000, 10000);
    setState(() => _subDelayMs = v);
    final platform = _p.platform;
    if (platform is NativePlayer) {
      platform.setProperty('sub-delay', (v / 1000).toStringAsFixed(3));
    }
    _wake();
  }

  void _setPrefs(VideoPrefs prefs) {
    // Aplica no vídeo desta tela (normal ou cheia) e avisa a página.
    widget.videoState.update(fit: prefs.fit, subtitleViewConfiguration: prefs.subtitles);
    widget.onPrefs(prefs);
  }

  // ---------- Próximo episódio ----------

  /// Em tela cheia há outra cópia dos controles por cima desta; só a de cima
  /// cuida da contagem e do próximo episódio.
  bool get _isTop => ModalRoute.of(context)?.isCurrent ?? true;

  void _checkNextCard() {
    if (!_isTop) return;
    final next = widget.hud.next;
    final remaining = _duration - _position;
    final near = next != null && _duration > Duration.zero && remaining <= _nextCardAt;
    if (near && !_nextDismissed && _countdown == null && _playing) {
      setState(() => _countdown = _countdownFrom);
      if (Device.isTv) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _countdown != null) _nextFocus.requestFocus();
        });
      }
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        if (!_playing) return; // pausado: a contagem espera
        final c = (_countdown ?? 1) - 1;
        if (c <= 0) {
          t.cancel();
          _playNext();
        } else {
          setState(() => _countdown = c);
        }
      });
    } else if (!near && _countdown != null) {
      // Voltou no tempo: o cartão some e pode aparecer de novo depois.
      _countdownTimer?.cancel();
      setState(() => _countdown = null);
    }
  }

  /// Entrou ou saiu de um trecho que dá para pular?
  void _checkSkip() {
    SkipTime? now;
    for (final s in widget.hud.skips) {
      if (s.contains(_position)) now = s;
    }
    if (now != _skip) _skipSince = _position;
    // Voltou no tempo dentro do trecho: conta de novo.
    if (_position < _skipSince) _skipSince = _position;
    final fresh = now != null && _position - _skipSince < _skipAlone;
    if (now == _skip && fresh == _skipFresh) return;
    final entered = now != null && now != _skip;
    setState(() {
      _skip = now;
      _skipFresh = fresh;
    });
    if (!Device.isTv || !_isTop) return;
    if (entered && _focus.hasPrimaryFocus) {
      // OK já pula; ◀ ▶ continuam avançando e voltando.
      _focusSkip();
    } else if (_skipFocus.hasFocus && (now == null || !fresh && !_visible)) {
      _focus.requestFocus();
    }
  }

  /// No quadro seguinte: o botão pode estar aparecendo agora.
  void _focusSkip() {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && _skip != null && _skipFocus.context != null) _skipFocus.requestFocus();
      })
      ..ensureVisualUpdate(); // pausado, nada mais pediria um quadro
  }

  void _skipNow() {
    final skip = _skip;
    if (skip == null) return;
    _focus.requestFocus();
    _seekTo(skip.end);
  }

  void _dismissNext() {
    _countdownTimer?.cancel();
    setState(() {
      _nextDismissed = true;
      _countdown = null;
    });
    _focus.requestFocus();
  }

  Future<void> _playNext() async {
    _countdownTimer?.cancel();
    setState(() => _countdown = null);
    if (widget.videoState.isFullscreen()) await widget.videoState.exitFullscreen();
    widget.onPlayNext();
  }

  // ---------- Teclado ----------

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    // Teclas de mídia (controle da TV, teclado, fone) valem sempre.
    if (e is KeyDownEvent) {
      if (k == LogicalKeyboardKey.mediaPlayPause ||
          (k == LogicalKeyboardKey.mediaPlay && !_playing) ||
          (k == LogicalKeyboardKey.mediaPause && _playing)) {
        _togglePlay();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.mediaTrackNext && widget.hud.next != null) {
        _playNext();
        return KeyEventResult.handled;
      }
    }
    if (k == LogicalKeyboardKey.mediaFastForward || k == LogicalKeyboardKey.mediaRewind) {
      _seekBy(k == LogicalKeyboardKey.mediaRewind ? -10 : 10);
      return KeyEventResult.handled;
    }
    // Foco num botão: setas e OK são dele (e os controles seguem visíveis).
    final navigation =
        k == LogicalKeyboardKey.arrowLeft ||
        k == LogicalKeyboardKey.arrowRight ||
        k == LogicalKeyboardKey.arrowUp ||
        k == LogicalKeyboardKey.arrowDown ||
        k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.gameButtonA ||
        k == LogicalKeyboardKey.space;
    if (navigation && !node.hasPrimaryFocus) {
      _wake();
      // TV, no botão de pular: ◀ ▶ são do vídeo.
      if (Device.isTv && _skipFocus.hasPrimaryFocus) {
        if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
          _focus.requestFocus();
          _arrowSeek(k == LogicalKeyboardKey.arrowLeft ? -10 : 10);
          return KeyEventResult.handled;
        }
        // Ele fica em cima da barra de tempo: ▼ desce para ela, e ▲ não tem para onde ir.
        if (k == LogicalKeyboardKey.arrowDown) {
          _focus.requestFocus();
          return KeyEventResult.handled;
        }
        if (k == LogicalKeyboardKey.arrowUp) return KeyEventResult.handled;
      }
      // TV: ▲ sai dos botões para a barra de tempo, onde ◀ ▶ avançam e voltam.
      if (Device.isTv && k == LogicalKeyboardKey.arrowUp && _panel == null && _countdown == null) {
        _focus.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.gameButtonA ||
        k == LogicalKeyboardKey.enter) {
      if (e is KeyDownEvent) _scrub != null ? _endScrub() : _togglePlay();
      return KeyEventResult.handled;
    }
    // TV: ▼ leva aos botões; ▲ mostra os controles e, se der para pular a
    // abertura, sobe até esse botão (o volume é o da TV).
    if (Device.isTv && (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown)) {
      _wake();
      if (k == LogicalKeyboardKey.arrowDown) {
        _playFocus.requestFocus();
      } else if (_skip != null) {
        _focusSkip();
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.keyK) {
      if (e is KeyDownEvent) _togglePlay();
    } else if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.keyJ) {
      _arrowSeek(-10);
    } else if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.keyL) {
      _arrowSeek(10);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _setVolume(_volume + 5);
      _flash(Icons.volume_up_rounded);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _setVolume(_volume - 5);
      _flash(_volume <= 5 ? Icons.volume_off_rounded : Icons.volume_down_rounded);
    } else if (k == LogicalKeyboardKey.keyF && e is KeyDownEvent) {
      _toggleFullscreen();
    } else if (k == LogicalKeyboardKey.keyM && e is KeyDownEvent) {
      _toggleMute();
      _flash(_volume > 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded);
    } else if (k == LogicalKeyboardKey.keyZ) {
      _setSubDelay(_subDelayMs - 100);
      _flash(Icons.subtitles_rounded);
    } else if (k == LogicalKeyboardKey.keyX) {
      _setSubDelay(_subDelayMs + 100);
      _flash(Icons.subtitles_rounded);
    } else if (k == LogicalKeyboardKey.keyN && e is KeyDownEvent && widget.hud.next != null) {
      _playNext();
    } else if (k == LogicalKeyboardKey.keyS && e is KeyDownEvent && _skip != null) {
      _skipNow();
    } else if (k == LogicalKeyboardKey.escape && e is KeyDownEvent) {
      if (_panel != null) {
        _closePanel();
      } else if (widget.videoState.isFullscreen()) {
        widget.videoState.exitFullscreen();
      } else {
        widget.onBack();
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // ---------- Layout ----------

  double? _subtitleBottom;

  /// Com os botões na tela, a legenda sobe para cima da barra de tempo; quando
  /// eles somem, volta para o lugar.
  void _placeSubtitle(bool controls, double safeBottom) {
    final rest = widget.hud.prefs.subtitles.padding;
    final bottom = !controls
        ? rest.bottom
        : Device.isPhone
        ? 96 + safeBottom
        : _desktop
        ? 112.0
        : 126.0;
    if (bottom == _subtitleBottom) return;
    _subtitleBottom = bottom;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.videoState.setSubtitleViewPadding(rest.copyWith(bottom: bottom), duration: Motion.medium);
    });
  }

  @override
  Widget build(BuildContext context) {
    final hud = widget.hud;
    final phone = Device.isPhone;
    final counting = _countdown != null && hud.next != null;
    // No celular, o painel e o cartão do próximo episódio usam a tela sozinhos.
    final show = phone
        ? _panel == null && (!_playing || _visible && !counting)
        : _visible || !_playing || _panel != null;
    hud.controlsShown = show;
    final remaining = _duration > _position ? _duration - _position : Duration.zero;
    final safe = MediaQuery.paddingOf(context);
    _placeSubtitle(show, safe.bottom);
    return PopScope(
      canPop:
          !Device.isAndroid ||
          _panel == null &&
              _scrub == null &&
              !(Device.isTv && _visible && _playing && !_focus.hasPrimaryFocus),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onSystemBack();
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: MouseRegion(
          cursor: show ? MouseCursor.defer : SystemMouseCursors.none,
          onHover: (_) => _wake(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Mouse: clique pausa/continua, duplo clique alterna a tela cheia.
              // Toque: um toque mostra/esconde os controles; dois, nos lados,
              // voltam/avançam 10 s, e no meio pausam.
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) {
                  _focus.requestFocus();
                  if (_panel != null) {
                    _closePanel();
                  } else if (d.kind == PointerDeviceKind.touch) {
                    _visible ? setState(() => _visible = false) : _wake();
                  } else {
                    _togglePlay();
                  }
                },
                onDoubleTapDown: (d) => _doubleTap = d,
                onDoubleTap: () {
                  final d = _doubleTap;
                  if (d == null || d.kind != PointerDeviceKind.touch) {
                    if (!Device.isAndroid) _toggleFullscreen();
                    return;
                  }
                  final x = d.localPosition.dx / MediaQuery.sizeOf(context).width;
                  if (x < 0.35) {
                    _seekBy(-10);
                  } else if (x > 0.65) {
                    _seekBy(10);
                  } else {
                    _togglePlay();
                  }
                },
              ),
              Align(
                alignment: Alignment(_feedbackSide, 0),
                child: _Feedback(key: ValueKey(_feedbackId), icon: _feedback),
              ),
              if (phone)
                Positioned.fill(
                  child: _Fade(
                    visible: show,
                    child: Look.of(context).isVoltz
                        ? _phoneChrome(context, remaining)
                        : _lookChrome(context, remaining),
                  ),
                )
              else ...[
                // Faixa de cima: voltar, título e números do motor.
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: _Fade(
                    visible: show,
                    child: _TopBar(
                      title: widget.title,
                      subtitle: widget.subtitle,
                      status: hud.status,
                      metrics: [
                        [?hud.metrics?.summary, ?hud.decoder].join('  ·  '),
                        ?hud.freezes,
                      ].join('\n'),
                      onBack: widget.onBack,
                    ),
                  ),
                ),
                // Faixa de baixo: tempo e botões.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _Fade(
                    visible: show,
                    child: Container(
                      padding: isCompact(context)
                          ? const EdgeInsets.fromLTRB(12, 70, 12, 12)
                          : EdgeInsets.fromLTRB(28 + safe.left, 70, 28 + safe.right, 18),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00000000), Color(0xB3000000), Color(0xE6000000)],
                          stops: [0, 0.55, 1],
                        ),
                      ),
                      child: _desktop
                          ? _desktopBar(context)
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    _TimeText(formatClock(_position)),
                                    const SizedBox(width: 14),
                                    Expanded(child: _seekBar()),
                                    const SizedBox(width: 14),
                                    _TimeText('-${formatClock(remaining)}'),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    _RoundButton(
                                      icon: _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                      tooltip: _playing ? 'Pausar (espaço)' : 'Tocar (espaço)',
                                      onPressed: _togglePlay,
                                      focusNode: _playFocus,
                                      size: 52,
                                      filled: true,
                                    ),
                                    const SizedBox(width: 6),
                                    _RoundButton(
                                      icon: Icons.replay_10_rounded,
                                      tooltip: 'Voltar 10 s (←)',
                                      onPressed: () => _seekBy(-10),
                                    ),
                                    _RoundButton(
                                      icon: Icons.forward_10_rounded,
                                      tooltip: 'Avançar 10 s (→)',
                                      onPressed: () => _seekBy(10),
                                    ),
                                    if (hud.next != null)
                                      _RoundButton(
                                        icon: Icons.skip_next_rounded,
                                        tooltip: 'Próximo episódio: ${hud.next!.code} (N)',
                                        onPressed: _playNext,
                                        busy: hud.nextLoading,
                                      ),
                                    const Spacer(),
                                    _RoundButton(
                                      icon: Icons.graphic_eq_rounded,
                                      tooltip: 'Áudio',
                                      onPressed: () => _openPanel(_Panel.audio),
                                      active: _panel == _Panel.audio,
                                    ),
                                    _RoundButton(
                                      icon: Icons.subtitles_rounded,
                                      tooltip: 'Legendas',
                                      onPressed: () => _openPanel(_Panel.subtitles),
                                      active: _panel == _Panel.subtitles || _panel == _Panel.style,
                                    ),
                                    _RoundButton(
                                      icon: Icons.aspect_ratio_rounded,
                                      tooltip: 'Aspecto da tela',
                                      onPressed: () => _openPanel(_Panel.screen),
                                      active: _panel == _Panel.screen,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ],
              // Por cima dos botões e do escurecido deles, sempre no mesmo lugar.
              if (_buffering && _playing)
                Center(
                  child: BufferingLogo(
                    title: widget.logoTitle,
                    logo: widget.logo,
                    player: _p,
                    visible: _stalled,
                  ),
                ),
              // Pular resumo ou abertura: em cima da barra de tempo, sempre no
              // mesmo lugar, com ou sem os controles.
              if (_skip != null &&
                  !_previewing &&
                  _scrub == null &&
                  !counting &&
                  _panel == null &&
                  (_skipFresh || show))
                Positioned(
                  right: (isCompact(context) ? 20 : 28) + safe.right,
                  bottom: phone
                      ? 108 + safe.bottom
                      : _desktop
                      ? 116
                      : 132,
                  child: _SkipButton(label: _skip!.kind.label, focusNode: _skipFocus, onTap: _skipNow),
                ),
              // Painel lateral.
              Positioned(
                top: phone && !_smallMenus ? 12 : null,
                bottom: phone
                    ? (_smallMenus ? 104 : 12) + safe.bottom
                    : _desktop
                    ? 104
                    : 118, // acima da barra de tempo e dos botões
                // No tablet e no emulador, os botões ficam embaixo à esquerda.
                left: phone && _smallMenus ? 20 + safe.left : null,
                right: phone
                    ? (_smallMenus ? null : 12 + safe.right)
                    : Device.isTv
                    ? 32
                    : 20,
                child: AnimatedSlide(
                  offset: _panel != null
                      ? Offset.zero
                      : phone && !_smallMenus
                      ? const Offset(0.06, 0)
                      : const Offset(0, 0.06),
                  duration: Motion.medium,
                  curve: Motion.curve,
                  child: AnimatedOpacity(
                    opacity: _panel == null ? 0 : 1,
                    duration: Motion.fast,
                    child: IgnorePointer(
                      ignoring: _panel == null,
                      child: ExcludeFocus(
                        excluding: _panel == null,
                        child: FocusScope(
                          node: _panelFocus,
                          child: _SidePanel(
                            panel: _panel ?? _Panel.audio,
                            player: _p,
                            prefs: hud.prefs,
                            onPrefs: _setPrefs,
                            tabNodes: _tabNodes,
                            onTab: (p) => setState(() => _panel = p),
                            onClose: _closePanel,
                            subDelayMs: _subDelayMs,
                            onSubDelay: _setSubDelay,
                            finder: hud.subtitles,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // Cartão do próximo episódio.
              // (No celular pausado, dá lugar aos botões; a contagem também espera.)
              if (counting && !(phone && show))
                Positioned(
                  right: 28 + (phone ? safe.right : 0),
                  bottom: phone
                      ? 24 + safe.bottom
                      : show
                      ? 150
                      : 40,
                  child: _NextCard(
                    next: hud.next!,
                    countdown: _countdown!,
                    total: _countdownFrom,
                    loading: hud.nextLoading,
                    focusNode: _nextFocus,
                    onPlay: _playNext,
                    onCancel: _dismissNext,
                  ),
                ),
              if (hud.nextError != null)
                Positioned(
                  right: 28,
                  // No celular, em cima: embaixo ficam os botões.
                  top: phone ? 76 + safe.top : null,
                  bottom: phone
                      ? null
                      : show
                      ? 150
                      : 40,
                  child: _Glass(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(hud.nextError!, style: const TextStyle(color: Colors.white)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Computador: a barra de tempo na largura toda e, embaixo, tudo numa linha.
  Widget _desktopBar(BuildContext context) {
    final hud = widget.hud;
    final compact = isCompact(context);
    Widget menu(_Panel panel, IconData icon, String label) {
      final on = _panel == panel || panel == _Panel.subtitles && _panel == _Panel.style;
      if (compact) {
        return _RoundButton(icon: icon, tooltip: label, onPressed: () => _openPanel(panel), active: on);
      }
      return FocusTile(
        onTap: () => _openPanel(panel),
        selected: on,
        radius: 8,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        builder: (_, _) => Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _seekBar(),
        const SizedBox(height: 4),
        Row(
          spacing: 2,
          children: [
            _RoundButton(
              icon: _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              tooltip: _playing ? 'Pausar (espaço)' : 'Tocar (espaço)',
              onPressed: _togglePlay,
              focusNode: _playFocus,
              size: 46,
              filled: true,
            ),
            _RoundButton(
              icon: Icons.replay_10_rounded,
              tooltip: 'Voltar 10 s (←)',
              onPressed: () => _seekBy(-10),
            ),
            _RoundButton(
              icon: Icons.forward_10_rounded,
              tooltip: 'Avançar 10 s (→)',
              onPressed: () => _seekBy(10),
            ),
            if (hud.next != null)
              _RoundButton(
                icon: Icons.skip_next_rounded,
                tooltip: 'Próximo episódio: ${hud.next!.code} (N)',
                onPressed: _playNext,
                busy: hud.nextLoading,
              ),
            _VolumeControl(volume: _volume, onChanged: _setVolume, onToggleMute: _toggleMute),
            const SizedBox(width: 14),
            _TimeText(formatClock(_position)),
            if (!compact)
              Text(
                ' / ${formatClock(_duration)}',
                style: const TextStyle(
                  color: Colors.white54,
                  fontSize: 13.5,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            const Spacer(),
            menu(_Panel.audio, Icons.graphic_eq_rounded, 'Áudio'),
            menu(_Panel.subtitles, Icons.subtitles_rounded, 'Legendas'),
            menu(_Panel.screen, Icons.aspect_ratio_rounded, 'Tela'),
            _RoundButton(
              icon: widget.videoState.isFullscreen()
                  ? Icons.fullscreen_exit_rounded
                  : Icons.fullscreen_rounded,
              tooltip: 'Tela cheia (F)',
              onPressed: _toggleFullscreen,
            ),
          ],
        ),
      ],
    );
  }

  Widget _seekBar() => _SeekBar(
    position: _position,
    duration: _duration,
    buffer: _buffer,
    preview: widget.hud.preview,
    selected: Device.isTv && _focus.hasPrimaryFocus,
    scrub: _scrub,
    onPreviewing: (v) => setState(() => _previewing = v),
    onSeek: _seekTo,
  );

  /// Celular: título em cima, tocar e pular no meio da tela, tempo e atalhos
  /// embaixo. Só os botões pegam o toque; no resto da tela, um toque
  /// esconde tudo e dois pulam 10 s.
  Widget _phoneChrome(BuildContext context, Duration remaining) {
    final hud = widget.hud;
    final safe = MediaQuery.paddingOf(context);
    final side = EdgeInsets.only(left: 20 + safe.left, right: 20 + safe.right);
    final roomy = !isCompact(context);
    Widget action(IconData icon, String label, VoidCallback onTap, {bool busy = false}) =>
        _TouchAction(icon: icon, label: label, onTap: onTap, busy: busy, showLabel: roomy);
    return Stack(
      fit: StackFit.expand,
      children: [
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xB3000000), Color(0x59000000), Color(0x59000000), Color(0xD9000000)],
                stops: [0, 0.3, 0.6, 1],
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: _TopBar(
            title: widget.title,
            subtitle: widget.subtitle,
            status: hud.status,
            metrics: null,
            onBack: widget.onBack,
            padding: side.copyWith(left: 8 + safe.left, top: 8 + safe.top),
          ),
        ),
        // Carregando, o meio da tela é do logo.
        Center(
          child: _Fade(
            visible: !_stalled,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 40,
              children: [
                _RoundButton(
                  icon: Icons.replay_10_rounded,
                  tooltip: 'Voltar 10 s',
                  size: 60,
                  onPressed: () => _seekBy(-10),
                ),
                _RoundButton(
                  icon: _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  tooltip: _playing ? 'Pausar' : 'Tocar',
                  size: 72,
                  filled: true,
                  focusNode: _playFocus,
                  onPressed: _togglePlay,
                ),
                _RoundButton(
                  icon: Icons.forward_10_rounded,
                  tooltip: 'Avançar 10 s',
                  size: 60,
                  onPressed: () => _seekBy(10),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Padding(
            padding: side.copyWith(bottom: 8 + safe.bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  spacing: 16,
                  children: [
                    _TimeText(formatClock(_position)),
                    Expanded(child: _seekBar()),
                    _TimeText('-${formatClock(remaining)}'),
                  ],
                ),
                Row(
                  children: [
                    action(Icons.graphic_eq_rounded, 'Áudio', () => _openPanel(_Panel.audio)),
                    action(Icons.subtitles_rounded, 'Legendas', () => _openPanel(_Panel.subtitles)),
                    action(Icons.aspect_ratio_rounded, 'Tela', () => _openPanel(_Panel.screen)),
                    const Spacer(),
                    if (hud.next != null)
                      action(Icons.skip_next_rounded, 'Próximo episódio', _playNext, busy: hud.nextLoading),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// "1:02:30" ou "4:05".
String formatClock(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

class _Fade extends StatelessWidget {
  const _Fade({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: ExcludeFocus(
        excluding: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: Motion.medium,
          curve: Motion.curve,
          child: child,
        ),
      ),
    );
  }
}

class _TimeText extends StatelessWidget {
  const _TimeText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.subtitle,
    required this.status,
    required this.metrics,
    required this.onBack,
    this.padding,
  });

  /// Celular: margens próprias e sem degradê (a tela toda já escurece).
  final EdgeInsets? padding;

  final String title;
  final String? subtitle;
  final engine.StreamStatus? status;
  final String? metrics;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding ?? const EdgeInsets.fromLTRB(20, 18, 20, 60),
      decoration: padding != null
          ? null
          : const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xCC000000), Color(0x00000000)],
              ),
            ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Na TV, voltar é o botão do controle.
          ExcludeFocus(
            excluding: Device.isTv,
            child: _RoundButton(icon: Icons.arrow_back_rounded, tooltip: 'Voltar (Esc)', onPressed: onBack),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 13.5),
                  ),
              ],
            ),
          ),
          if (status != null || (metrics ?? '').isNotEmpty) _StatsPill(status: status, metrics: metrics),
        ],
      ),
    );
  }
}

/// Números reais do motor enquanto toca.
class _StatsPill extends StatelessWidget {
  const _StatsPill({required this.status, required this.metrics});

  final engine.StreamStatus? status;

  /// "início 3,2 s · sem travadas".
  final String? metrics;

  @override
  Widget build(BuildContext context) {
    final s = status;
    final parts = <String>[];
    if (s != null) {
      final total = s.totalBytes.toInt();
      final done = s.progressBytes.toInt();
      final percent = total > 0 ? (100 * done / total).clamp(0, 100).toStringAsFixed(0) : '0';
      parts.addAll(['${s.peersLive} pares', '${s.downSpeed.toStringAsFixed(1)} MiB/s', '$percent%']);
    }
    if (metrics != null && metrics!.isNotEmpty) parts.add(metrics!);
    if (_desktop) {
      return Text(
        parts.join('  ·  '),
        style: const TextStyle(
          color: Colors.white70,
          fontSize: 13,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      );
    }
    return _Glass(
      radius: 20,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.hub_rounded, size: 16, color: Colors.white70),
            const SizedBox(width: 8),
            Text(
              parts.join('  ·  '),
              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

class _Glass extends StatelessWidget {
  const _Glass({required this.child, this.radius = 16});

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return PanelSurface(radius: radius, child: child);
  }
}

/// Botão redondo: fundo aparece no hover; `filled` é o play grande.
class _RoundButton extends StatefulWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 44,
    this.filled = false,
    this.active = false,
    this.busy = false,
    this.focusNode,
  });

  final FocusNode? focusNode;
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final double size;
  final bool filled;
  final bool active;
  final bool busy;

  @override
  State<_RoundButton> createState() => _RoundButtonState();
}

class _RoundButtonState extends State<_RoundButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final tvFocus = Device.isTv && _hover;
    final bg = tvFocus
        ? Colors.white
        : widget.filled && !_desktop
        ? (Device.isTv ? Colors.white.withValues(alpha: 0.2) : Colors.white)
        : widget.active
        ? Colors.white.withValues(alpha: 0.24)
        : Colors.white.withValues(alpha: _hover ? 0.14 : 0);
    // Na TV só o botão em foco é branco.
    final fg = tvFocus || (widget.filled && Device.isPhone) ? Colors.black : Colors.white;
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: Pressable(
        onHighlight: (v) => setState(() => _hover = v),
        focusNode: widget.focusNode,
        onTap: widget.busy ? null : widget.onPressed,
        child: AnimatedScale(
          scale: _hover && !_desktop ? 1.08 : 1,
          duration: Motion.fast,
          child: AnimatedContainer(
            duration: Motion.fast,
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(_desktop ? 8 : widget.size / 2),
              color: bg,
            ),
            child: widget.busy
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : Icon(widget.icon, color: fg, size: widget.size * (widget.filled ? 0.58 : 0.55)),
          ),
        ),
      ),
    );
  }
}

/// Ícone de volume; no hover abre uma barrinha ao lado.
class _VolumeControl extends StatefulWidget {
  const _VolumeControl({required this.volume, required this.onChanged, required this.onToggleMute});

  final double volume;
  final ValueChanged<double> onChanged;
  final VoidCallback onToggleMute;

  @override
  State<_VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends State<_VolumeControl> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final v = widget.volume;
    final icon = v <= 0
        ? Icons.volume_off_rounded
        : v < 50
        ? Icons.volume_down_rounded
        : Icons.volume_up_rounded;
    return MouseRegion(
      onEnter: (_) => setState(() => _open = true),
      onExit: (_) => setState(() => _open = false),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _RoundButton(icon: icon, tooltip: 'Volume (M para mudo)', onPressed: widget.onToggleMute),
          AnimatedContainer(
            duration: Motion.medium,
            curve: Motion.curve,
            width: _open || !isCompact(context) ? 100 : 0,
            child: ClipRect(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 4,
                  activeTrackColor: Colors.white,
                  inactiveTrackColor: Colors.white24,
                  thumbColor: Colors.white,
                  overlayShape: SliderComponentShape.noOverlay,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                ),
                // Sem foco: depois de mexer no volume, as teclas seguem no vídeo.
                child: ExcludeFocus(
                  child: Slider(value: v.clamp(0, 100), max: 100, onChanged: widget.onChanged),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Barra de tempo: trilho, parte já carregada, parte assistida e bolinha.
/// Engrossa no hover e mostra o quadro e o tempo do ponto sob o mouse.
class _SeekBar extends StatefulWidget {
  const _SeekBar({
    required this.position,
    required this.duration,
    required this.buffer,
    required this.onSeek,
    required this.preview,
    required this.onPreviewing,
    this.selected = false,
    this.scrub,
  });

  final FramePreview? preview;

  /// O mouse ou o dedo entrou na barra, ou saiu dela.
  final ValueChanged<bool> onPreviewing;

  /// TV: ponto escolhido com ◀ ▶, para onde o vídeo ainda não foi.
  final Duration? scrub;

  /// TV: a barra está com o foco (◀ ▶ avançam e voltam).
  final bool selected;

  final Duration position;
  final Duration duration;
  final Duration buffer;
  final ValueChanged<Duration> onSeek;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _hoverX;
  double? _dragValue; // 0..1 enquanto arrasta

  static final double _height = Device.isPhone ? 44 : 28;

  double _fraction(Duration d) {
    final total = widget.duration.inMilliseconds;
    return total <= 0 ? 0 : (d.inMilliseconds / total).clamp(0.0, 1.0);
  }

  @override
  void didUpdateWidget(_SeekBar old) {
    super.didUpdateWidget(old);
    final scrub = widget.scrub;
    if (scrub == old.scrub) return;
    // Avisa quem desenha a prévia: só depois deste desenho.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.scrub != scrub) return;
      scrub == null ? widget.preview?.hide() : widget.preview?.show(scrub, widget.duration);
    });
  }

  @override
  void dispose() {
    widget.preview?.hide();
    super.dispose();
  }

  /// Ponteiro em [x] na barra de largura [w]; `null` quando sai dela.
  void _point(double? x, double w) {
    final was = _hoverX != null;
    setState(() => _hoverX = x?.clamp(0.0, w));
    x == null ? widget.preview?.hide() : widget.preview?.show(_at(x / w), widget.duration);
    if (was != (x != null)) widget.onPreviewing(x != null);
  }

  Duration _at(double f) => widget.duration * f.clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        final active = widget.selected || widget.scrub != null || _hoverX != null || _dragValue != null;
        final played = _dragValue ?? _fraction(widget.scrub ?? widget.position);
        final bubbleX = widget.scrub != null ? w * played : _hoverX;
        final loaded = _fraction(widget.buffer);
        final barH = active ? 7.0 : 4.0;
        final look = Look.of(context);
        final styled = Device.isPhone && !look.isVoltz;
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          onHover: (e) => _point(e.localPosition.dx, w),
          // Arrastando com o botão apertado, o mouse pode sair da barra.
          onExit: (_) => _dragValue == null ? _point(null, w) : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (e) => widget.onSeek(_at(e.localPosition.dx / w)),
            onHorizontalDragStart: (e) {
              _dragValue = (e.localPosition.dx / w).clamp(0.0, 1.0);
              _point(e.localPosition.dx, w);
            },
            onHorizontalDragUpdate: (e) {
              _dragValue = (e.localPosition.dx / w).clamp(0.0, 1.0);
              _point(e.localPosition.dx, w);
            },
            onHorizontalDragCancel: () {
              if (_dragValue == null) return; // foi só um clique
              _dragValue = null;
              _point(null, w);
            },
            onHorizontalDragEnd: (_) {
              final v = _dragValue;
              _dragValue = null;
              // Solto, a prévia some; o mouse que ainda estiver na barra a traz de
              // volta no próximo movimento.
              _point(null, w);
              if (v != null) widget.onSeek(_at(v));
            },
            child: SizedBox(
              // Alvo maior para o dedo.
              height: _height,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  if (styled)
                    _LookTrack(look: look, played: played, loaded: loaded)
                  else ...[
                    AnimatedContainer(
                      duration: Motion.fast,
                      height: barH,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    AnimatedContainer(
                      duration: Motion.fast,
                      height: barH,
                      width: w * loaded,
                      decoration: BoxDecoration(
                        color: Colors.white38,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    AnimatedContainer(
                      duration: Motion.fast,
                      height: barH,
                      width: w * played,
                      decoration: BoxDecoration(color: look.accent, borderRadius: BorderRadius.circular(4)),
                    ),
                    Positioned(
                      left: w * played - 8,
                      child: AnimatedScale(
                        // Sem mouse não há "passar por cima": a bolinha fica à vista.
                        scale: active ? 1 : (Device.isPhone ? 0.75 : 0),
                        duration: Motion.fast,
                        child: Container(
                          width: 16,
                          height: 16,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white,
                            boxShadow: [BoxShadow(color: Colors.black45, blurRadius: 6)],
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (bubbleX != null && widget.duration > Duration.zero)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: _height - 2,
                      child: CustomSingleChildLayout(
                        delegate: _AtX(bubbleX),
                        child: _PreviewBubble(
                          preview: widget.preview,
                          time: widget.scrub ?? _at(bubbleX / w),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Centraliza o balão em [x], sem deixar que ele passe das pontas da barra.
class _AtX extends SingleChildLayoutDelegate {
  const _AtX(this.x);

  final double x;

  @override
  Size getSize(BoxConstraints constraints) => Size(constraints.maxWidth, 0);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => const BoxConstraints();

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
    (x - child.width / 2).clamp(0.0, (size.width - child.width).clamp(0.0, double.infinity)),
    -child.height,
  );

  @override
  bool shouldRelayout(_AtX old) => old.x != x;
}

/// Quadro e tempo do ponto escolhido na barra. Sem imagem, só o tempo.
class _PreviewBubble extends StatelessWidget {
  const _PreviewBubble({required this.preview, required this.time});

  final FramePreview? preview;
  final Duration time;

  static final double _width = Device.isTv ? 256 : (Device.isPhone ? 168 : 216);

  @override
  Widget build(BuildContext context) {
    final label = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Text(
        formatClock(time),
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.white,
          fontSize: Device.isTv ? 15 : 12.5,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
    final preview = this.preview;
    return DecoratedBox(
      decoration: BoxDecoration(color: const Color(0xE61A1A1A), borderRadius: BorderRadius.circular(8)),
      child: preview == null
          ? label
          : ValueListenableBuilder(
              valueListenable: preview.shot,
              builder: (context, shot, _) {
                final image = shot.image;
                if (image == null && !shot.loading) return label;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(3, 3, 3, 0),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: SizedBox(
                          width: _width,
                          height: _width * (image == null ? 9 / 16 : image.height / image.width),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              const ColoredBox(color: Colors.black),
                              if (image != null)
                                RawImage(
                                  image: image,
                                  fit: BoxFit.cover,
                                  filterQuality: FilterQuality.medium,
                                  // O quadro anterior, escurecido, até o deste ponto chegar.
                                  opacity: AlwaysStoppedAnimation(shot.loading ? 0.35 : 1),
                                ),
                              if (shot.loading) const _LateSpinner(),
                            ],
                          ),
                        ),
                      ),
                    ),
                    label,
                  ],
                );
              },
            ),
    );
  }
}

/// Só aparece quando a imagem demora, para não piscar a cada movimento.
class _LateSpinner extends StatefulWidget {
  const _LateSpinner();

  @override
  State<_LateSpinner> createState() => _LateSpinnerState();
}

class _LateSpinnerState extends State<_LateSpinner> {
  late final Timer _timer;
  bool _late = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _late = true);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_late) return const SizedBox.shrink();
    return const Center(
      child: SizedBox.square(
        dimension: 22,
        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70),
      ),
    );
  }
}

/// Ícone grande que aparece e some no centro ao tocar/pausar/pular.
class _Feedback extends StatefulWidget {
  const _Feedback({super.key, required this.icon});

  final IconData? icon;

  @override
  State<_Feedback> createState() => _FeedbackState();
}

class _FeedbackState extends State<_Feedback> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );

  @override
  void initState() {
    super.initState();
    if (widget.icon != null) _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icon = widget.icon;
    if (icon == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeOut.transform(_c.value);
          return Opacity(
            opacity: (1 - t).clamp(0.0, 1.0),
            child: Transform.scale(
              scale: 0.8 + 0.5 * t,
              child: Container(
                width: 88,
                height: 88,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x80000000)),
                child: Icon(icon, color: Colors.white, size: 48),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Painel de vidro à direita com abas: Áudio, Legendas, Estilo e Tela.
class _SidePanel extends StatelessWidget {
  const _SidePanel({
    required this.panel,
    required this.player,
    required this.prefs,
    required this.onPrefs,
    required this.tabNodes,
    required this.onTab,
    required this.onClose,
    required this.subDelayMs,
    required this.onSubDelay,
    required this.finder,
  });

  /// Legendas de fora do arquivo. `null` até o vídeo aparecer.
  final SubtitleFinder? finder;
  final int subDelayMs;
  final ValueChanged<int> onSubDelay;
  final _Panel panel;
  final Player player;
  final VideoPrefs prefs;
  final ValueChanged<VideoPrefs> onPrefs;
  final Map<_Panel, FocusNode> tabNodes;
  final ValueChanged<_Panel> onTab;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    const tabs = {
      _Panel.audio: 'Áudio',
      _Panel.subtitles: 'Legendas',
      _Panel.style: 'Estilo',
      _Panel.screen: 'Tela',
    };
    // Do tamanho do conteúdo, até um limite (aí rola), sem cobrir o tempo e os
    // botões. No celular
    // deitado a tela é baixa: usa a altura toda.
    return ConstrainedBox(
      constraints: Device.isPhone && !_smallMenus
          ? const BoxConstraints.tightFor(width: 360)
          : Device.isTv
          ? BoxConstraints(
              minWidth: 380,
              maxWidth: 380,
              maxHeight: MediaQuery.sizeOf(context).height - 118 - 64,
            )
          : BoxConstraints(
              // Dedo: linhas e botões maiores.
              maxWidth: _desktop ? 320 : 360,
              minWidth: _desktop ? 320 : 360,
              maxHeight: MediaQuery.sizeOf(context).height * 0.6,
            ),
      child: _Glass(
        radius: _smallMenus ? 10 : 20,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Cada botão abre só o seu menu. A aparência da legenda é o
            // único que fica um nível abaixo.
            if (_smallMenus) ...[
              if (panel == _Panel.style)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                  child: FocusTile(
                    radius: 8,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                    onTap: () => onTab(_Panel.subtitles),
                    builder: (_, _) => const Row(
                      spacing: 8,
                      children: [
                        Icon(Icons.arrow_back_rounded, size: 18),
                        Text(
                          'Aparência da legenda',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
            ] else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 6, 6),
                child: Row(
                  children: [
                    for (final e in tabs.entries)
                      Expanded(
                        child: _Tab(
                          label: e.value,
                          node: tabNodes[e.key]!,
                          selected: panel == e.key,
                          onTap: () => onTab(e.key),
                        ),
                      ),
                    // TV: o Voltar do controle fecha.
                    if (!Device.isTv)
                      IconButton(
                        tooltip: 'Fechar (Esc)',
                        onPressed: onClose,
                        icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 20),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Colors.white12),
            ],
            Flexible(
              child: AnimatedSize(
                duration: Motion.fast,
                curve: Motion.curve,
                alignment: Alignment.bottomCenter,
                child: KeyedSubtree(key: ValueKey(panel), child: _body(context)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    switch (panel) {
      case _Panel.audio:
        return _PlayingTrack(
          player: player,
          kind: 'audio',
          builder: (context, playing) {
            final current = currentTrack(player.state.track.audio.id, playing);
            final tracks = player.state.tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
            return _OptionList(
              empty: 'Este arquivo tem só uma faixa de áudio.',
              options: [
                for (final t in tracks)
                  _Option.track(
                    trackLabel(t.language, t.title, t.id),
                    selected: t.id == current,
                    onTap: () => player.setAudioTrack(t),
                  ),
              ],
              showEmptyWhen: tracks.length <= 1,
            );
          },
        );
      case _Panel.subtitles:
        // Montada de novo a cada aviso: a mesma lista não se redesenharia.
        Widget list() => _PlayingTrack(
          player: player,
          kind: 'sub',
          builder: (context, playing) {
            final current = player.state.track.subtitle;
            final tracks = player.state.tracks.subtitle
                .where((t) => t.id != 'auto' && t.id != 'no' && t.title != SubtitleFinder.mark)
                .toList();
            final finder = this.finder;
            final outside = finder?.found ?? const [];
            final many = <String, int>{};
            return _OptionList(
              empty: finder != null && finder.searching
                  ? 'Procurando legendas…'
                  : 'Nenhuma legenda encontrada para este vídeo.',
              showEmptyWhen: tracks.isEmpty && outside.isEmpty,
              options: [
                _Option(
                  label: 'Sem legenda',
                  selected: current.id == 'no',
                  onTap: () => player.setSubtitleTrack(SubtitleTrack.no()),
                ),
                if (tracks.isNotEmpty || outside.isNotEmpty)
                  _Option(
                    label: 'Automática',
                    hint: switch (tracks.where((t) => current.id == 'auto' && t.id == playing).firstOrNull) {
                      final t? => 'Agora: ${trackLabel(t.language, t.title, t.id).name}',
                      null => 'Português, quando o áudio não for',
                    },
                    selected: current.id == 'auto',
                    onTap: () async {
                      await player.setSubtitleTrack(SubtitleTrack.auto());
                      await finder?.auto();
                    },
                  ),
                for (final t in tracks)
                  _Option.track(
                    switch (trackLabel(t.language, t.title, t.id)) {
                      final label when isPictureSubtitle(t.codec) => (
                        name: label.name,
                        detail: Device.isTv ? 'Em imagem: esta TV não mostra' : 'Em imagem',
                      ),
                      final label => label,
                    },
                    selected: t.id == current.id,
                    onTap: () => player.setSubtitleTrack(t),
                  ),
                for (final s in outside)
                  _Option(
                    label: languageName(subtitleLanguage(s.lang)) ?? 'Idioma não informado',
                    hint: s == finder!.loading
                        ? 'Baixando…'
                        : s == finder.failed
                        ? 'Não abriu: ${finder.error}'
                        : s.fileIdx != null
                        ? 'Do torrent: ${s.source}'
                        : '${s.source} · ${many.update('${s.lang} ${s.source}', (n) => n + 1, ifAbsent: () => 1)}',
                    selected: s == finder.chosen,
                    onTap: () => finder.pick(s),
                  ),
              ],
              footer: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (finder != null && finder.searching && tracks.isNotEmpty)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(14, 6, 14, 10),
                      child: Text(
                        'Procurando mais legendas…',
                        style: TextStyle(color: Colors.white60, fontSize: 13),
                      ),
                    ),
                  if ((tracks.isNotEmpty || outside.isNotEmpty) && current.id != 'no')
                    _DelayControl(ms: subDelayMs, onChanged: onSubDelay),
                  if (_smallMenus)
                    FocusTile(
                      radius: 8,
                      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                      onTap: () => onTab(_Panel.style),
                      builder: (_, c) => Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Aparência',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded, size: 20, color: c.muted),
                        ],
                      ),
                    )
                  // TV: já existe a aba Estilo.
                  else if (!Device.isTv)
                    TextButton.icon(
                      onPressed: () => onTab(_Panel.style),
                      icon: const Icon(Icons.text_fields_rounded, size: 18),
                      label: const Text('Aparência da legenda'),
                    ),
                ],
              ),
            );
          },
        );
        return finder == null ? list() : ListenableBuilder(listenable: finder!, builder: (_, _) => list());
      case _Panel.style:
        return _StyleEditor(prefs: prefs, onPrefs: onPrefs);
      case _Panel.screen:
        const labels = {
          VideoAspect.original: ('Original', 'Imagem inteira, com faixas pretas'),
          VideoAspect.fill: ('Preencher a tela', 'Sem faixas pretas, corta um pouco das bordas'),
          VideoAspect.stretch: ('Esticar', 'Ocupa tudo, pode achatar a imagem'),
        };
        return _OptionList(
          options: [
            for (final a in VideoAspect.values)
              _Option(
                label: labels[a]!.$1,
                hint: labels[a]!.$2,
                selected: prefs.aspect == a,
                onTap: () => onPrefs(prefs.copyWith(aspect: a)),
              ),
          ],
        );
    }
  }
}

/// Qual faixa está tocando de verdade, segundo o mpv: no automático, o player só
/// guarda "auto", e o menu ficaria sem nenhuma marcada.
class _PlayingTrack extends StatefulWidget {
  const _PlayingTrack({required this.player, required this.kind, required this.builder});

  final Player player;

  /// Nome no mpv: `audio` ou `sub`.
  final String kind;
  final Widget Function(BuildContext context, String? id) builder;

  @override
  State<_PlayingTrack> createState() => _PlayingTrackState();
}

class _PlayingTrackState extends State<_PlayingTrack> {
  String? _id;
  late final List<StreamSubscription<Object?>> _subs;

  @override
  void initState() {
    super.initState();
    final stream = widget.player.stream;
    _subs = [stream.track.listen((_) => _read()), stream.tracks.listen((_) => _read())];
    _read();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _read() async {
    final mpv = widget.player.platform;
    if (mpv is! NativePlayer) return;
    try {
      final id = await mpv.getProperty('current-tracks/${widget.kind}/id');
      if (mounted) setState(() => _id = id.isEmpty ? null : id);
    } catch (_) {
      // Player fechando: o menu fecha junto.
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _id);
}

class _Tab extends StatelessWidget {
  const _Tab({required this.label, required this.node, required this.selected, required this.onTap});

  final FocusNode node;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FocusTile(
      focusNode: node,
      onTap: onTap,
      selected: selected,
      padding: EdgeInsets.symmetric(vertical: Device.isAndroid ? 12 : 9),
      builder: (context, c) => Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: selected || c.focused ? c.fg : c.muted,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          fontSize: Device.isTv ? 14 : 13,
        ),
      ),
    );
  }
}

class _Option {
  const _Option({required this.label, required this.selected, required this.onTap, this.hint});

  _Option.track(({String name, String? detail}) track, {required this.selected, required this.onTap})
    : label = track.name,
      hint = track.detail;

  final String label;
  final String? hint;
  final bool selected;
  final VoidCallback onTap;
}

class _OptionList extends StatelessWidget {
  const _OptionList({required this.options, this.empty, this.showEmptyWhen = false, this.footer});

  final List<_Option> options;
  final String? empty;
  final bool showEmptyWhen;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(8),
      children: [
        for (final o in options)
          FocusTile(
            onTap: o.onTap,
            selected: o.selected,
            radius: _smallMenus ? 8 : 12,
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: Device.isAndroid ? 14 : 10),
            builder: (context, c) => Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        o.label,
                        style: TextStyle(
                          fontSize: Device.isTv ? 16 : 14,
                          fontWeight: o.selected ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                      if (o.hint != null) Text(o.hint!, style: TextStyle(color: c.muted, fontSize: 12.5)),
                    ],
                  ),
                ),
                if (o.selected)
                  Icon(Icons.check_rounded, color: c.focused ? c.fg : Look.of(context).link, size: 22),
              ],
            ),
          ),
        if (showEmptyWhen && empty != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Text(empty!, style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
          ),
        if (footer != null) Align(alignment: Alignment.centerLeft, child: footer!),
      ],
    );
  }
}

/// Fundo, cor e tamanho da legenda, com efeito na hora.
class _StyleEditor extends StatelessWidget {
  const _StyleEditor({required this.prefs, required this.onPrefs});

  final VideoPrefs prefs;
  final ValueChanged<VideoPrefs> onPrefs;

  @override
  Widget build(BuildContext context) {
    const label = TextStyle(
      color: Colors.white70,
      fontWeight: FontWeight.w700,
      fontSize: 12.5,
      letterSpacing: 0.4,
    );
    Widget chips<T>(List<(T, String, Color?)> items, T selected, ValueChanged<T> onTap) => Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (value, text, dot) in items)
          FocusTile(
            onTap: () => onTap(value),
            selected: value == selected,
            color: Colors.white.withValues(alpha: 0.05),
            radius: 20,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            builder: (context, c) => Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                if (dot != null)
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: dot,
                      shape: BoxShape.circle,
                      border: Border.all(color: c.muted, width: 0.5),
                    ),
                  ),
                Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                if (value == selected)
                  Icon(Icons.check_rounded, size: 18, color: c.focused ? c.fg : Look.of(context).link),
              ],
            ),
          ),
      ],
    );
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(16),
      children: [
        const Text('FUNDO', style: label),
        const SizedBox(height: 8),
        chips<SubtitleBackground>(
          const [
            (SubtitleBackground.none, 'Sem fundo', null),
            (SubtitleBackground.black, 'Fundo preto', null),
          ],
          prefs.background,
          (v) => onPrefs(prefs.copyWith(background: v)),
        ),
        const SizedBox(height: 18),
        const Text('COR', style: label),
        const SizedBox(height: 8),
        chips<SubtitleColor>(
          const [
            (SubtitleColor.white, 'Branca', Colors.white),
            (SubtitleColor.yellow, 'Amarela', Color(0xFFFFE14D)),
          ],
          prefs.color,
          (v) => onPrefs(prefs.copyWith(color: v)),
        ),
        const SizedBox(height: 18),
        const Text('TAMANHO', style: label),
        const SizedBox(height: 8),
        chips<double>(
          [
            for (var i = 0; i < VideoPrefs.fontSizes.length; i++)
              (VideoPrefs.fontSizes[i], VideoPrefs.fontSizeLabels[i], null),
          ],
          prefs.fontSize,
          (v) => onPrefs(prefs.copyWith(fontSize: v)),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF3A4A5A), Color(0xFF8A7A5A)]),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            'Assim fica a legenda.',
            textAlign: TextAlign.center,
            style: prefs.subtitles.style.copyWith(fontSize: prefs.fontSize * 0.55),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => onPrefs(VideoPrefs(aspect: prefs.aspect, preferPtAudio: prefs.preferPtAudio)),
            child: const Text('Restaurar padrão'),
          ),
        ),
      ],
    );
  }
}

/// "Pular abertura" e "Pular resumo".
class _SkipButton extends StatefulWidget {
  const _SkipButton({required this.label, required this.focusNode, required this.onTap});

  final String label;
  final FocusNode focusNode;
  final VoidCallback onTap;

  @override
  State<_SkipButton> createState() => _SkipButtonState();
}

class _SkipButtonState extends State<_SkipButton> {
  bool _on = false;

  @override
  Widget build(BuildContext context) {
    // TV: branco só com o foco, como no resto do app.
    final white = !Device.isTv || _on;
    final fg = white ? const Color(0xFF141414) : Colors.white;
    return Pressable(
      focusNode: widget.focusNode,
      onHighlight: (v) => setState(() => _on = v),
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: Motion.fast,
        padding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
        decoration: BoxDecoration(
          color: white
              ? Colors.white.withValues(alpha: _on || Device.isTv ? 1 : 0.92)
              : const Color(0xD92A2A2A),
          borderRadius: BorderRadius.circular(corner(24)),
          boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 16, offset: Offset(0, 4))],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Text(
              widget.label,
              style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w700),
            ),
            Icon(Icons.fast_forward_rounded, color: fg, size: 22),
          ],
        ),
      ),
    );
  }
}

/// Cartão "Próximo episódio" com contagem regressiva.
class _NextCard extends StatelessWidget {
  const _NextCard({
    required this.next,
    required this.countdown,
    required this.total,
    required this.loading,
    required this.focusNode,
    required this.onPlay,
    required this.onCancel,
  });

  final NextEpisode next;
  final int countdown;
  final int total;
  final bool loading;
  final FocusNode focusNode;
  final VoidCallback onPlay;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 380,
      child: _Glass(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 128,
                  height: 72,
                  child: NetImage(
                    url: next.episode.thumbnail ?? next.target.background,
                    icon: Icons.tv_rounded,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PRÓXIMO EPISÓDIO EM ${countdown}S',
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${next.code} · ${next.title}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        FilledButton.icon(
                          focusNode: focusNode,
                          style: FilledButton.styleFrom(
                            backgroundColor: Device.isTv ? null : Colors.white,
                            foregroundColor: Device.isTv ? null : Colors.black,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: loading ? null : onPlay,
                          icon: SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              value: loading ? null : 1 - countdown / total,
                              strokeWidth: 2.5,
                              color: Device.isTv ? Colors.grey : Colors.black,
                              backgroundColor: Colors.black12,
                            ),
                          ),
                          label: const Text('Assistir agora'),
                        ),
                        const SizedBox(width: 6),
                        TextButton(
                          onPressed: onCancel,
                          style: TextButton.styleFrom(
                            foregroundColor: Device.isTv ? null : Colors.white70,
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text('Cancelar'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Atraso da legenda: − e + de 0,1 s (Z/X no teclado), valor no meio e zerar.
class _DelayControl extends StatelessWidget {
  const _DelayControl({required this.ms, required this.onChanged});

  final int ms;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final seconds = (ms.abs() / 1000).toStringAsFixed(1).replaceAll('.', ',');
    final label = '${ms == 0 ? '' : (ms > 0 ? '+' : '−')}$seconds s';
    Widget step(IconData icon, String tip, int delta) => Device.isTv
        ? FocusTile(
            onTap: () => onChanged(ms + delta),
            repeat: true,
            color: Colors.white.withValues(alpha: 0.12),
            radius: 22,
            padding: const EdgeInsets.all(10),
            builder: (_, _) => Icon(icon, size: 24, semanticLabel: tip),
          )
        : IconButton(
            tooltip: tip,
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.08)),
            onPressed: () => onChanged(ms + delta),
            icon: Icon(icon, size: 18, color: Colors.white),
          );
    if (_desktop) {
      return Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Colors.white12)),
        ),
        child: Row(
          children: [
            const Expanded(
              child: Text('Atraso', style: TextStyle(color: Colors.white, fontSize: 14)),
            ),
            if (ms != 0) TextButton(onPressed: () => onChanged(0), child: const Text('Zerar')),
            step(Icons.remove_rounded, 'Adiantar 0,1 s (Z)', -100),
            SizedBox(
              width: 64,
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            step(Icons.add_rounded, 'Atrasar 0,1 s (X)', 100),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'ATRASO DA LEGENDA',
            style: TextStyle(
              color: Colors.white60,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              step(Icons.remove_rounded, 'Adiantar 0,1 s (Z)', -100),
              Expanded(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: ms == 0 ? Colors.white : Look.of(context).link,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              step(Icons.add_rounded, 'Atrasar 0,1 s (X)', 100),
              const SizedBox(width: 4),
              // TV: sempre ativo, para o foco não se perder ao zerar.
              TextButton(
                onPressed: ms == 0 && !Device.isTv ? null : () => onChanged(0),
                child: const Text('Zerar'),
              ),
            ],
          ),
          const Text(
            'Legenda antes da fala: use +. Depois da fala: use −.',
            style: TextStyle(color: Colors.white38, fontSize: 11.5),
          ),
        ],
      ),
    );
  }
}
