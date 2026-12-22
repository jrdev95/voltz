import 'package:material_ui/material_ui.dart';

import '../util/device.dart';

/// Abre uma janela do app: no celular em pé, um painel que sobe de baixo, perto
/// do polegar; no computador e na TV, uma caixa no meio da tela.
Future<T?> showPanel<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  if (!isCompact(context)) {
    return showDialog<T>(context: context, builder: builder, barrierDismissible: barrierDismissible);
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: barrierDismissible,
    enableDrag: barrierDismissible,
    showDragHandle: true,
    backgroundColor: const Color(0xFF1E1E1E),
    builder: builder,
  );
}

/// O conteúdo de [showPanel], com os mesmos campos do `AlertDialog`. No
/// celular, os botões ocupam a largura toda, com o principal em cima.
class AppPanel extends StatelessWidget {
  const AppPanel({super.key, this.icon, this.title, this.content, this.actions = const []});

  final Widget? icon;
  final Widget? title;
  final Widget? content;

  /// Na ordem do `AlertDialog`: o principal por último.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    if (!isCompact(context)) {
      return AlertDialog(icon: icon, title: title, scrollable: true, content: content, actions: actions);
    }
    final theme = Theme.of(context);
    const label = TextStyle(fontSize: 15, fontWeight: FontWeight.w700);
    return Theme(
      data: theme.copyWith(
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), textStyle: label),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            foregroundColor: Colors.white70,
            textStyle: label,
          ),
        ),
      ),
      child: _SheetBody(
        children: [
          if (icon != null) ...[Center(child: icon), const SizedBox(height: 16)],
          if (title != null)
            DefaultTextStyle.merge(
              style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              child: title!,
            ),
          if (content != null) ...[
            const SizedBox(height: 12),
            DefaultTextStyle.merge(
              style: theme.textTheme.bodyMedium?.copyWith(
                height: 1.5,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              child: content!,
            ),
          ],
          const SizedBox(height: 24),
          for (final a in actions.reversed) ...[a, const SizedBox(height: 4)],
        ],
      ),
    );
  }
}

/// Uma escolha de [showOptions].
class AppOption<T> {
  const AppOption(this.value, this.label, {this.icon, this.selected = false, this.danger = false});

  final T value;
  final String label;
  final IconData? icon;
  final bool selected;

  /// Apaga ou tira algo: em vermelho.
  final bool danger;
}

/// Lista de ações ou escolhas. Devolve a escolhida, ou `null` se fechou.
Future<T?> showOptions<T>(
  BuildContext context, {
  required String title,
  Widget? header,
  required List<AppOption<T>> options,
}) {
  return showPanel<T>(
    context: context,
    builder: (context) {
      final theme = Theme.of(context);
      final compact = isCompact(context);
      final heading = Text(title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700));
      final rows = [
        for (final (i, o) in options.indexed)
          ListTile(
            autofocus: Device.isTv && i == 0,
            minTileHeight: 56,
            contentPadding: EdgeInsets.symmetric(horizontal: compact ? 8 : 24),
            shape: compact ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)) : null,
            iconColor: o.danger ? theme.colorScheme.error : Colors.white,
            textColor: o.danger ? theme.colorScheme.error : Colors.white,
            leading: o.icon == null ? null : Icon(o.icon),
            title: Text(o.label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            trailing: o.selected ? Icon(Icons.check_rounded, color: theme.colorScheme.primary) : null,
            onTap: () => Navigator.pop(context, o.value),
          ),
      ];
      if (!compact) return SimpleDialog(title: heading, children: rows);
      return _SheetBody(children: [header ?? heading, const SizedBox(height: 16), ...rows]);
    },
  );
}

class _SheetBody extends StatelessWidget {
  const _SheetBody({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        // Acima do teclado, quando houver, e da barra de gestos.
        12 + MediaQuery.viewInsetsOf(context).bottom + MediaQuery.viewPaddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}
