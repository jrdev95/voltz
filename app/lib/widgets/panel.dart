import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../util/device.dart';
import 'focus_tile.dart';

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
      final dialog = AlertDialog(
        icon: icon,
        title: title,
        scrollable: true,
        content: content,
        actions: actions,
      );
      return Device.isTv ? _FirstFocus(child: dialog) : dialog;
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
      if (Device.isTv) return _tvOptions(context, title, options);
      final heading = Text(title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700));
      final rows = [
        for (final o in options)
          ListTile(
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

/// Teclas do controle num campo de texto (na TV; fora dela não muda nada).
///
/// OK num campo vazio abre o teclado, em vez de "concluir" sem nada escrito.
class TvFieldKeys extends StatelessWidget {
  const TvFieldKeys({super.key, required this.isEmpty, required this.child});

  final bool Function() isEmpty;
  final Widget child;

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final field = FocusManager.instance.primaryFocus;
    // O botão de colar fica dentro do campo e tem o próprio OK.
    if (field?.context?.findAncestorWidgetOfExactType<EditableText>() == null) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final select = k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.gameButtonA;
    if (select || k == LogicalKeyboardKey.enter) {
      if (e is! KeyDownEvent || !select && !isEmpty()) return KeyEventResult.ignored;
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => !Device.isTv
      ? child
      : Focus(canRequestFocus: false, skipTraversal: true, onKeyEvent: _onKey, child: child);
}

/// TV: um aviso já abre com um botão em foco (o primeiro, que é o que não muda
/// nada). Com um campo de texto, o foco é dele.
class _FirstFocus extends StatefulWidget {
  const _FirstFocus({required this.child});

  final Widget child;

  @override
  State<_FirstFocus> createState() => _FirstFocusState();
}

class _FirstFocusState extends State<_FirstFocus> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final scope = FocusScope.of(context);
      if (scope.focusedChild == null) scope.nextFocus();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// TV: começa na opção atual, e a em foco fica branca.
Widget _tvOptions<T>(BuildContext context, String title, List<AppOption<T>> options) {
  final current = options.indexWhere((o) => o.selected);
  return Dialog(
    child: SizedBox(
      width: 440,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
            ),
            for (final (i, o) in options.indexed)
              FocusTile(
                autofocus: i == (current < 0 ? 0 : current),
                onTap: () => Navigator.pop(context, o.value),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                builder: (context, c) => Row(
                  spacing: 16,
                  children: [
                    if (o.icon != null) Icon(o.icon, size: 24),
                    Expanded(
                      child: Text(o.label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    ),
                    if (o.selected) const Icon(Icons.check_rounded, size: 22),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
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

/// Pede um texto ou número num painel. `null` se a pessoa desistiu.
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String label,
  String? help,
  required String initial,
  bool number = false,
  String action = 'Salvar',
}) {
  var text = initial;
  return showPanel<String>(
    context: context,
    builder: (context) => AppPanel(
      title: Text(title),
      content: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: TvFieldKeys(
          isEmpty: () => text.isEmpty,
          child: TextFormField(
            initialValue: initial,
            autofocus: true,
            keyboardType: number ? TextInputType.number : TextInputType.text,
            inputFormatters: [if (number) FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: label, helperText: help, helperMaxLines: 2),
            onChanged: (v) => text = v,
            onEditingComplete: () {}, // continua no campo se não fechar
            onFieldSubmitted: (v) {
              // Vazio, não há o que confirmar.
              if (v.trim().isNotEmpty || initial.isNotEmpty) Navigator.pop(context, v.trim());
            },
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, text.trim()), child: Text(action)),
      ],
    ),
  );
}
