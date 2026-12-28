import 'package:material_ui/material_ui.dart';

import '../player/watch_history.dart';
import '../util/look.dart';

/// O ✓ no canto da imagem de um episódio já visto até o fim. Dentro de um [Stack].
class WatchedBadge extends StatelessWidget {
  const WatchedBadge(this.videoId, {super.key});

  final String videoId;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 8,
      right: 8,
      child: ListenableBuilder(
        listenable: WatchHistory.instance,
        builder: (context, _) => !WatchHistory.instance.isWatched(videoId)
            ? const SizedBox.shrink()
            : Semantics(
                label: 'Visto',
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: const BoxDecoration(color: Color(0xD9141414), shape: BoxShape.circle),
                  child: Icon(Icons.check_rounded, size: 18, color: Look.of(context).accent),
                ),
              ),
      ),
    );
  }
}
