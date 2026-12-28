part of 'player_controls.dart';

/// Os controles do celular nos visuais Material, HyperOS e Nothing. São os
/// mesmos botões e toques do visual do Voltz, só com outro desenho.
extension _LookChrome on _PlayerControlsState {
  Widget _lookChrome(BuildContext context, Duration remaining) {
    final look = Look.of(context);
    final hud = widget.hud;
    final safe = MediaQuery.paddingOf(context);
    final left = 20 + safe.left;
    final right = 20 + safe.right;
    final nothing = look.kind == AppLook.nothing;
    final actions = [
      (Icons.graphic_eq_rounded, 'Áudio', () => _openPanel(_Panel.audio), false),
      (Icons.subtitles_rounded, 'Legendas', () => _openPanel(_Panel.subtitles), false),
      (Icons.aspect_ratio_rounded, 'Tela', () => _openPanel(_Panel.screen), false),
      if (hud.next != null) (Icons.skip_next_rounded, 'Próximo episódio', _playNext, hud.nextLoading),
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                // O relógio grande precisa de mais contraste no meio da tela.
                colors: nothing
                    ? const [Color(0xB3000000), Color(0x80000000), Color(0x80000000), Color(0xD9000000)]
                    : const [Color(0xB3000000), Color(0x4D000000), Color(0x4D000000), Color(0xB3000000)],
                stops: const [0, 0.3, 0.6, 1],
              ),
            ),
          ),
        ),
        Positioned(
          left: left - 8,
          right: right,
          top: 10 + safe.top,
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: _TopBar(
                  title: widget.title,
                  subtitle: widget.subtitle,
                  status: hud.status,
                  metrics: null,
                  onBack: widget.onBack,
                  padding: EdgeInsets.zero,
                ),
              ),
              _lookActions(look, actions),
            ],
          ),
        ),
        // Carregando, o meio da tela é do logo.
        if (nothing)
          Positioned(
            left: left + 4,
            right: right,
            top: 0,
            bottom: 24,
            child: Row(
              children: [
                Expanded(child: _bigClock(look)),
                _Fade(visible: !_stalled, child: _lookTransport(look)),
              ],
            ),
          )
        else
          Center(
            child: _Fade(visible: !_stalled, child: _lookTransport(look)),
          ),
        Positioned(left: left, right: right, bottom: 14 + safe.bottom, child: _lookTimeline(look, remaining)),
      ],
    );
  }

  Widget _lookButton(
    Look look,
    IconData icon,
    String label,
    VoidCallback onTap, {
    required Size size,
    required Color color,
    Color foreground = Colors.white,
    BorderRadius? shape,
    double iconSize = 24,
    bool busy = false,
    FocusNode? focusNode,
  }) => IconButton(
    tooltip: label,
    focusNode: focusNode,
    style: IconButton.styleFrom(
      backgroundColor: color,
      disabledBackgroundColor: color,
      foregroundColor: foreground,
      fixedSize: size,
      minimumSize: size,
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: RoundedRectangleBorder(borderRadius: shape ?? BorderRadius.circular(size.shortestSide / 2)),
    ),
    onPressed: busy ? null : onTap,
    icon: busy
        ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: foreground))
        : Icon(icon, size: iconSize),
  );

  Widget _lookActions(Look look, List<(IconData, String, VoidCallback, bool)> actions) {
    const near = Radius.circular(8);
    const far = Radius.circular(24);
    final material = look.kind == AppLook.material;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: switch (look.kind) {
        AppLook.material => 4,
        AppLook.nothing => 10,
        _ => 0,
      },
      children: [
        for (final (i, (icon, label, onTap, busy)) in actions.indexed)
          _lookButton(
            look,
            icon,
            label,
            onTap,
            busy: busy,
            size: Size(look.kind == AppLook.nothing ? 48 : 52, 48),
            color: switch (look.kind) {
              AppLook.material => look.bar,
              AppLook.nothing => Colors.black,
              _ => Colors.transparent,
            },
            // Material: botões colados, redondos só nas pontas do grupo.
            shape: !material
                ? null
                : BorderRadius.horizontal(
                    left: i == 0 ? far : near,
                    right: i == actions.length - 1 ? far : near,
                  ),
          ),
      ],
    );
    return look.kind == AppLook.hyper ? _videoGlass(look, 24, row) : row;
  }

  /// Vidro sem desfoque: desfocar um vídeo custaria caro em todo quadro dele.
  Widget _videoGlass(Look look, double radius, Widget child) =>
      LookCard(radius: radius, color: look.background.withValues(alpha: 0.62), child: child);

  Widget _lookTransport(Look look) {
    final playIcon = _playing ? Icons.pause_rounded : Icons.play_arrow_rounded;
    final playLabel = _playing ? 'Pausar' : 'Tocar';
    Widget skip(IconData icon, String label, int seconds, Size size, Color color) =>
        _lookButton(look, icon, label, () => _seekBy(seconds), size: size, color: color, iconSize: 32);
    switch (look.kind) {
      case AppLook.material:
        const side = Size(80, 68);
        return Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 20,
          children: [
            skip(Icons.replay_10_rounded, 'Voltar 10 s', -10, side, look.bar),
            SizedBox.square(
              dimension: 116,
              child: CustomPaint(
                painter: CookiePainter(look.play),
                child: _lookButton(
                  look,
                  playIcon,
                  playLabel,
                  _togglePlay,
                  size: const Size.square(116),
                  color: Colors.transparent,
                  foreground: look.onPlay,
                  iconSize: 56,
                  focusNode: _playFocus,
                ),
              ),
            ),
            skip(Icons.forward_10_rounded, 'Avançar 10 s', 10, side, look.bar),
          ],
        );
      case AppLook.hyper:
        const side = Size.square(64);
        return _videoGlass(
          look,
          46,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 28,
              children: [
                skip(Icons.replay_10_rounded, 'Voltar 10 s', -10, side, Colors.transparent),
                _lookButton(
                  look,
                  playIcon,
                  playLabel,
                  _togglePlay,
                  size: const Size.square(72),
                  color: look.play,
                  foreground: look.onPlay,
                  iconSize: 42,
                  focusNode: _playFocus,
                ),
                skip(Icons.forward_10_rounded, 'Avançar 10 s', 10, side, Colors.transparent),
              ],
            ),
          ),
        );
      default:
        const side = Size.square(66);
        return Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            skip(Icons.replay_10_rounded, 'Voltar 10 s', -10, side, Colors.black),
            _lookButton(
              look,
              playIcon,
              playLabel,
              _togglePlay,
              size: const Size.square(96),
              color: Colors.white,
              foreground: Colors.black,
              iconSize: 52,
              focusNode: _playFocus,
            ),
            skip(Icons.forward_10_rounded, 'Avançar 10 s', 10, side, Colors.black),
          ],
        );
    }
  }

  /// Nothing: onde o vídeo está, em letras de pontos bem grandes. Não pega o
  /// toque: em volta dele, tocar continua escondendo os controles.
  Widget _bigClock(Look look) => IgnorePointer(
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            formatClock(_position),
            style: look.display(96).copyWith(color: Colors.white, height: 1),
          ),
        ),
        Text(
          'de ${formatClock(_duration)}',
          style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );

  Widget _lookTimeline(Look look, Duration remaining) {
    if (look.kind == AppLook.nothing) return _seekBar();
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: Row(
        spacing: 16,
        children: [
          _TimeText(formatClock(_position)),
          Expanded(child: _seekBar()),
          _TimeText('-${formatClock(remaining)}'),
        ],
      ),
    );
    if (look.kind == AppLook.hyper) return _videoGlass(look, 30, SizedBox(height: 60, child: row));
    return Container(
      height: 60,
      decoration: BoxDecoration(color: look.bar, borderRadius: BorderRadius.circular(30)),
      child: row,
    );
  }
}

/// A barra de tempo de cada visual: onda, faixa grossa ou pontos.
class _LookTrack extends StatelessWidget {
  const _LookTrack({required this.look, required this.played, required this.loaded});

  final Look look;
  final double played;
  final double loaded;

  @override
  Widget build(BuildContext context) => switch (look.kind) {
    AppLook.material => CustomPaint(
      size: const Size(double.infinity, 32),
      painter: WavePainter(
        value: played,
        buffer: loaded,
        color: look.accent,
        track: look.accent.withValues(alpha: 0.22),
        loaded: look.accent.withValues(alpha: 0.4),
        stroke: 5,
        amplitude: 5,
        length: 30,
        thumb: 24,
      ),
    ),
    AppLook.nothing => CustomPaint(
      size: const Size(double.infinity, 32),
      painter: DotBarPainter(value: played, buffer: loaded, now: look.accent),
    ),
    _ => ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: SizedBox(
        height: 18,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Colors.white24),
            for (final (part, color) in [(loaded, Colors.white30), (played, look.accent)])
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: part.clamp(0.0, 1.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(9)),
                ),
              ),
          ],
        ),
      ),
    ),
  };
}
