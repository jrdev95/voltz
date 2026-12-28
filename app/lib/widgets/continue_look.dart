part of 'continue_row.dart';

/// Altura da fileira "Continuar assistindo" em cada visual.
double _lookRowHeight(AppLook kind) => switch (kind) {
  AppLook.material => 104,
  AppLook.hyper => 172,
  _ => 180,
};

/// Os cartões nos visuais Material, HyperOS e Nothing. Tocar volta ao vídeo;
/// segurar abre as opções, que incluem a página do título.
extension _LookContinue on _ContinueCardState {
  Widget lookCard(Look look) {
    final card = switch (look.kind) {
      AppLook.material => _materialCard(look),
      AppLook.hyper => _hyperCard(look),
      _ => _frame(look),
    };
    return Semantics(
      button: true,
      label: '${widget.entry.target.name}. $_left',
      excludeSemantics: true,
      onTap: _resume,
      onLongPress: _menu,
      child: Pressable(focusNode: widget.focusNode, onLongPress: _menu, onTap: _resume, child: card),
    );
  }

  Widget _name(double size) => Text(
    widget.entry.target.name,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(color: Colors.white, fontSize: size, fontWeight: FontWeight.w700),
  );

  Widget _about(Look look, double size) {
    final e = widget.entry;
    final episode = e.target.season == null || e.target.episode == null
        ? null
        : 'T${e.target.season} EP${e.target.episode}';
    return Text(
      [?episode, if (_left.isNotEmpty) _left else _stoppedAt].join('  '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: look.muted, fontSize: size),
    );
  }

  Widget _materialCard(Look look) {
    final e = widget.entry;
    final t = e.target;
    return Container(
      width: 288,
      height: 92,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: look.card, borderRadius: BorderRadius.circular(look.cardRadius)),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: SizedBox(width: 60, height: 76, child: NetImage(url: t.poster ?? t.background)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _name(15),
                const SizedBox(height: 2),
                _about(look, 13),
                if (!e.upNext) ...[
                  const SizedBox(height: 6),
                  CustomPaint(
                    size: const Size(double.infinity, 14),
                    painter: WavePainter(
                      value: e.progress,
                      color: look.accent,
                      track: look.accent.withValues(alpha: 0.24),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Builder(
            builder: (button) => IconButton(
              tooltip: 'Opções',
              onPressed: () => _menu(anchor: button),
              icon: Icon(Icons.more_vert_rounded, size: 20, color: look.muted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _hyperCard(Look look) {
    final e = widget.entry;
    return SizedBox(
      width: 176,
      height: 160,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(look.cardRadius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            NetImage(url: e.target.background ?? e.target.poster),
            Positioned(
              left: 6,
              right: 6,
              bottom: 6,
              child: LookCard(
                radius: 22,
                // Sem desfoque de verdade: são vários cartões rolando juntos.
                color: look.background.withValues(alpha: 0.74),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _name(14),
                      _about(look, 12),
                      if (!e.upNext) ...[
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: e.progress,
                            minHeight: 5,
                            color: look.accent,
                            backgroundColor: Colors.white24,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            CustomPaint(painter: GlassEdgePainter(look.cardRadius)),
          ],
        ),
      ),
    );
  }

  Widget _frame(Look look) {
    final e = widget.entry;
    return SizedBox(
      width: 176,
      height: 168,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: Column(
          children: [
            Expanded(
              child: SizedBox.expand(child: NetImage(url: e.target.background ?? e.target.poster)),
            ),
            Container(
              color: look.card,
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _name(13),
                  _about(look, 12),
                  if (!e.upNext) ...[
                    const SizedBox(height: 6),
                    CustomPaint(
                      size: const Size(double.infinity, 5),
                      painter: DotBarPainter(
                        value: e.progress,
                        now: look.accent,
                        rows: 1,
                        radius: 2,
                        step: 7,
                      ),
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
