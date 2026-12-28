import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../util/app_error.dart';
import '../util/device.dart';
import '../util/image_size.dart';
import '../util/look.dart';
import '../util/disk_image.dart';
import 'panel.dart';

/// Durações e curvas usadas no app inteiro, para as animações combinarem.
abstract final class Motion {
  static const fast = Duration(milliseconds: 160);
  static const medium = Duration(milliseconds: 320);
  static const slow = Duration(milliseconds: 650);
  static const curve = Curves.easeOutCubic;
}

/// Cartão vermelho de erro, com título, mensagem e dica opcional.
class ErrorCard extends StatelessWidget {
  const ErrorCard({super.key, this.title = 'Erro', required this.message, this.hint});

  final String title;
  final String message;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = TextStyle(color: colors.onErrorContainer);
    return Card(
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: text.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(message, style: text),
            if (hint != null) ...[const SizedBox(height: 4), Text(hint!, style: text)],
          ],
        ),
      ),
    );
  }
}

/// O mesmo cartão a partir de uma falha qualquer: frase, dica e número.
class FailureCard extends StatelessWidget {
  const FailureCard({super.key, this.title = 'Falha ao carregar', required this.error});

  final String title;
  final Object error;

  @override
  Widget build(BuildContext context) {
    final e = AppError.from(error);
    return ErrorCard(title: '$title · erro ${e.code}', message: e.message, hint: e.hint);
  }
}

/// Aviso rápido de falha: "Falha ao remover: frase (erro N)".
void showFailureToast(BuildContext context, String what, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text('$what: ${AppError.from(error).line}', maxLines: 3, overflow: TextOverflow.ellipsis),
    ),
  );
}

/// Janela de falha: fica até a pessoa fechar e funciona com o controle da TV.
/// Devolve `true` se escolher "Tentar de novo".
Future<bool> showFailure(BuildContext context, String title, Object error) async {
  final e = AppError.from(error);
  var details = false;
  final retry = await showPanel<bool>(
    context: context,
    builder: (context) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      return StatefulBuilder(
        builder: (context, setState) => AppPanel(
          icon: Icon(Icons.error_outline_rounded, size: 40, color: colors.error),
          title: Text(title, textAlign: TextAlign.center),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: colors.error.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'Erro ${e.code}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.error,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(e.message, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
                if (e.hint != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    e.hint!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ],
                if (details) ...[
                  const SizedBox(height: 16),
                  Text(e.detail, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => setState(() => details = !details),
              child: Text(details ? 'Ocultar detalhes' : 'Detalhes'),
            ),
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Fechar')),
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Tentar de novo'),
            ),
          ],
        ),
      );
    },
  );
  return retry ?? false;
}

/// Mensagem centralizada para listas vazias.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      child: Column(
        children: [
          Icon(icon, size: 48, color: color),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: color),
          ),
        ],
      ),
    );
  }
}

/// Indicador de carregamento centralizado.
class Loading extends StatelessWidget {
  const Loading({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(48),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}

/// Bloco cinza que pulsa: ocupa o lugar do conteúdo enquanto ele carrega.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.width, this.height, this.radius = 12});

  final double? width;
  final double? height;
  final double radius;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return FadeTransition(
      opacity: Tween<double>(
        begin: 0.35,
        end: 0.8,
      ).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(widget.radius)),
      ),
    );
  }
}

/// Altura das capas nas fileiras da tela inicial. Menor no celular em pé e nas
/// telas baixas (TV e celular deitado), onde a capa grande tomaria a tela.
double posterHeightOf(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  if (size.width < 640) return 180; // quase três capas por tela
  return size.height < 620 ? 210 : 280;
}

/// Imagem da internet que nunca quebra a tela e aparece com um fade suave.
/// Sem URL, carregando ou com erro, mostra um fundo neutro com ícone.
class NetImage extends StatelessWidget {
  const NetImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.icon = Icons.movie,
    this.alignment = Alignment.center,
  });

  final String? url;
  final BoxFit fit;
  final IconData icon;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: colors.surfaceContainerHigh,
      child: Center(child: Icon(icon, color: colors.onSurfaceVariant.withValues(alpha: 0.5))),
    );
    final u = url;
    if (u == null || u.isEmpty) return placeholder;
    // Abre a imagem já no tamanho em que aparece. Um fundo em 4K ocupa 33 MB
    // inteiro, e a rolagem engasga quando ele chega à placa de vídeo.
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.devicePixelRatioOf(context);
        final portrait = box.maxHeight > box.maxWidth;
        int? pixels(double v) => !v.isFinite || v <= 0
            ? null
            : Device.isTv
            ? (v * scale).ceil()
            : decodeSize(v * scale);
        // Espaço quase quadrado: a imagem deitada é cortada dos lados, então
        // precisa de mais largura do que aparece.
        final width = box.maxHeight.isFinite ? math.max(box.maxWidth, box.maxHeight * 16 / 9) : box.maxWidth;
        return _image(
          u,
          placeholder,
          cacheWidth: portrait ? null : pixels(Device.isTv || fit != BoxFit.cover ? box.maxWidth : width),
          cacheHeight: portrait ? pixels(box.maxHeight) : null,
        );
      },
    );
  }

  Widget _image(String u, Widget placeholder, {int? cacheWidth, int? cacheHeight}) {
    final provider = ResizeImage.resizeIfNeeded(cacheWidth, cacheHeight, DiskImage(u));
    return Image(
      image: provider,
      fit: fit,
      alignment: alignment,
      gaplessPlayback: true, // ao mudar de tamanho, a antiga fica até a nova abrir
      errorBuilder: (_, _, _) {
        provider.evict(); // tenta de novo quando a imagem reaparecer
        return placeholder;
      },
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded) return SizedBox.expand(child: child);
        // TV: sem transição, e nada pintado atrás da imagem pronta.
        if (Device.isTv) return frame == null ? placeholder : SizedBox.expand(child: child);
        return Stack(
          fit: StackFit.expand,
          children: [
            placeholder,
            AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: Motion.medium,
              curve: Motion.curve,
              child: child,
            ),
          ],
        );
      },
    );
  }
}

/// Rótulo em português para o tipo de conteúdo do protocolo de addons.
String kindLabel(String kind) {
  switch (kind) {
    case 'movie':
      return 'Filme';
    case 'series':
      return 'Série';
    case 'tv':
      return 'TV';
    case 'channel':
      return 'Canal';
    default:
      return kind;
  }
}

/// Cabeçalho das telas: título, uma linha de explicação e ações à direita.
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, required this.subtitle, this.trailing});

  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = colors.onSurfaceVariant;
    final look = Look.of(context);
    // Celular em pé: título com a ação ao lado e a explicação embaixo, na
    // largura toda. O menu já mostra o ícone da tela.
    if (isCompact(context)) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: look.isVoltz
                        ? theme.textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                          )
                        : look.display(32),
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 4),
            Text(subtitle, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
          ],
        ),
      );
    }
    return Padding(
      // TV: alinhado com o texto das linhas, que têm margem própria.
      padding: Device.isTv
          ? const EdgeInsets.fromLTRB(16, 16, 0, 20)
          : const EdgeInsets.symmetric(vertical: 24),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(subtitle, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Seção em cartão: superfície com leve degradê e borda fina, ícone num
/// bloquinho colorido, título, descrição curta e conteúdo.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.child,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// Ação opcional no canto do título.
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (isWide(context)) {
      // Computador: sem cartão em volta; o espaço separa as seções.
      return Padding(
        padding: const EdgeInsets.only(bottom: 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                ?trailing,
              ],
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(
                subtitle!,
                style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant, height: 1.4),
              ),
            ],
            const SizedBox(height: 16),
            child,
          ],
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: Colors.white.withValues(alpha: 0.05),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 20, color: colors.primary),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 2),
                    Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 18),
          child,
        ],
      ),
    );
  }
}

/// Cantos: retos no computador, macios onde se toca ou se vê de longe.
double corner(double soft) => Device.isSoft ? soft : 8;

/// Largura máxima e margens padrão das telas de conteúdo (Addons, Trackers,
/// Painel, Ajustes).
class PageBody extends StatefulWidget {
  const PageBody({super.key, required this.children, this.maxWidth = 960});

  final List<Widget> children;
  final double maxWidth;

  @override
  State<PageBody> createState() => _PageBodyState();
}

class _PageBodyState extends State<PageBody> {
  final _scrolled = ValueNotifier(false);

  @override
  void dispose() {
    _scrolled.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth == 0) _scrolled.value = n.metrics.pixels > 4;
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final bg = Look.of(context).background;
    return Stack(
      children: [
        Align(
          // Computador e TV: alinhado com o menu.
          alignment: Device.isPhone && !isWide(context) ? Alignment.topCenter : Alignment.topLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widget.maxWidth),
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: ListView(
                // Soma a barra de status do celular (zero no computador).
                padding: isCompact(context)
                    ? EdgeInsets.fromLTRB(
                        16,
                        8 + MediaQuery.paddingOf(context).top,
                        16,
                        // Mais o menu, quando ele flutua sobre a lista.
                        32 + MediaQuery.paddingOf(context).bottom,
                      )
                    : Device.isTv
                    ? const EdgeInsets.fromLTRB(32, 0, 48, 40)
                    : EdgeInsets.fromLTRB(48, 8 + MediaQuery.paddingOf(context).top, 48, 48),
                children: widget.children,
              ),
            ),
          ),
        ),
        // Celular: o que rola some antes de passar por trás da barra de status.
        if (isCompact(context))
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: MediaQuery.paddingOf(context).top + 8,
            child: IgnorePointer(
              child: ValueListenableBuilder(
                valueListenable: _scrolled,
                builder: (context, on, child) =>
                    AnimatedOpacity(opacity: on ? 1 : 0, duration: Motion.fast, child: child),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        bg.withValues(alpha: 0.95),
                        bg.withValues(alpha: 0.9),
                        bg.withValues(alpha: 0),
                      ],
                      stops: const [0, 0.7, 1],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Itens lado a lado com a mesma largura; no celular em pé, um embaixo do outro.
class AdaptiveRow extends StatelessWidget {
  const AdaptiveRow({super.key, required this.children, this.spacing = 16});

  final List<Widget> children;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    if (isCompact(context)) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: spacing, children: children);
    }
    return Row(
      spacing: spacing,
      children: [for (final c in children) Expanded(child: c)],
    );
  }
}

/// Campo com o botão ao lado; no celular em pé, o botão fica embaixo.
class AddFieldRow extends StatelessWidget {
  const AddFieldRow({super.key, required this.field, required this.button});

  final Widget field;
  final Widget button;

  @override
  Widget build(BuildContext context) {
    if (isCompact(context)) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: [field, button]);
    }
    return Row(
      spacing: 12,
      children: [
        Expanded(child: field),
        button,
      ],
    );
  }
}

/// Recuo à esquerda das fileiras (títulos e capas). A tela inicial passa por
/// baixo da barra lateral, então recua mais; as outras telas usam o padrão.
class RowInset extends InheritedWidget {
  const RowInset({super.key, required this.left, required super.child});

  final double left;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RowInset>()?.left ?? 56;

  @override
  bool updateShouldNotify(RowInset old) => old.left != left;
}
