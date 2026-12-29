import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../util/fonts.dart';
import '../util/device.dart';
import '../util/look.dart';
import '../util/tv_text.dart';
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
  return _showSheet(context: context, builder: builder, barrierDismissible: barrierDismissible);
}

Future<T?> _showSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: barrierDismissible,
    enableDrag: barrierDismissible,
    showDragHandle: true,
    backgroundColor: Look.of(context).sheet,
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
    final label = appText(size: 15, weight: FontWeight.w700);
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
  Offset? at,
}) {
  if (isWide(context)) return _menu(context, options, at);
  // Celular deitado: também um painel de baixo.
  final open = Device.isTv ? showPanel<T> : _showSheet<T>;
  return open(
    context: context,
    builder: (context) {
      final theme = Theme.of(context);
      if (Device.isTv) return _tvOptions(context, title, options);
      final heading = Text(title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700));
      final rows = [
        for (final o in options)
          ListTile(
            minTileHeight: 56,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            iconColor: o.danger ? theme.colorScheme.error : Colors.white,
            textColor: o.danger ? theme.colorScheme.error : Colors.white,
            leading: o.icon == null ? null : Icon(o.icon),
            title: Text(o.label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            trailing: o.selected ? Icon(Icons.check_rounded, color: theme.colorScheme.primary) : null,
            onTap: () => Navigator.pop(context, o.value),
          ),
      ];
      return _SheetBody(children: [header ?? heading, const SizedBox(height: 16), ...rows]);
    },
  );
}

const _menuRow = 40.0;

/// Computador: um menu pequeno, colado no que foi clicado ([at], ou em cima do
/// botão dono de [context]). Sem escurecer a tela nem repetir o título.
Future<T?> _menu<T>(BuildContext context, List<AppOption<T>> options, Offset? at) {
  final screen = Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
  final box = context.findRenderObject()! as RenderBox;
  // Em cima do botão, para não cobrir o que vem depois dele na página; embaixo
  // só quando não cabe. A altura é a das linhas mais a margem do menu.
  final height = options.length * _menuRow + 16;
  final button = box.localToGlobal(Offset.zero, ancestor: screen);
  final above = button.dy - height - 4;
  final anchor = at != null
      ? at & Size.zero
      : Offset(button.dx, above >= 8 ? above : button.dy + box.size.height + 4) & Size(box.size.width, 0);
  final red = Theme.of(context).colorScheme.error;
  return showMenu<T>(
    context: context,
    position: RelativeRect.fromRect(anchor, Offset.zero & screen.size),
    constraints: const BoxConstraints(minWidth: 200),
    items: [
      for (final o in options)
        PopupMenuItem(
          value: o.value,
          height: _menuRow,
          child: Row(
            spacing: 12,
            children: [
              if (o.icon != null) Icon(o.icon, size: 19, color: o.danger ? red : Colors.white70),
              Expanded(
                child: Text(
                  o.label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: o.danger ? red : Colors.white,
                  ),
                ),
              ),
              if (o.selected) const Icon(Icons.check_rounded, size: 18),
            ],
          ),
        ),
    ],
  );
}

/// TV: campo de texto de um painel. OK abre o teclado da TV sobre ele.
class TvInput extends StatefulWidget {
  const TvInput({
    super.key,
    required this.controller,
    required this.hint,
    this.kind = 'text',
    this.onChanged,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;

  /// "text", "url" ou "number".
  final String kind;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String> onSubmitted;

  @override
  State<TvInput> createState() => _TvInputState();
}

class _TvInputState extends State<TvInput> {
  final _node = FocusNode();
  Timer? _opening;

  @override
  void initState() {
    super.initState();
    // Já abre digitando, depois de o painel assentar no lugar.
    _opening = Timer(const Duration(milliseconds: 350), _edit);
  }

  @override
  void dispose() {
    _opening?.cancel();
    _node.dispose();
    super.dispose();
  }

  void _edit() {
    if (!mounted) return;
    TvText.edit(
      context,
      text: widget.controller.text,
      hint: widget.hint,
      radius: 12,
      kind: widget.kind,
      onChanged: (t) {
        widget.controller.text = t;
        widget.onChanged?.call(t);
      },
      onSubmitted: (t) {
        TvText.close();
        widget.onSubmitted(t);
      },
      onClosed: () => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _node.requestFocus();
      }),
    );
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 52,
    child: ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => FocusTile(
        focusNode: _node,
        autofocus: true,
        onTap: _edit,
        color: Colors.white.withValues(alpha: 0.08),
        builder: (_, c) {
          final empty = widget.controller.text.isEmpty;
          return Align(
            alignment: Alignment.centerLeft,
            child: Text(
              empty ? widget.hint : widget.controller.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 15, color: empty ? c.muted : c.fg),
            ),
          );
        },
      ),
    ),
  );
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
  // Vazio, não há o que confirmar.
  void submit(BuildContext context, String v) {
    if (v.trim().isNotEmpty || initial.isNotEmpty) Navigator.pop(context, v.trim());
  }

  final typed = TextEditingController(text: initial);
  return showPanel<String>(
    context: context,
    builder: (context) => AppPanel(
      title: Text(title),
      content: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Device.isTv
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  TvInput(
                    controller: typed,
                    hint: label,
                    kind: number ? 'number' : 'text',
                    onChanged: (v) => text = v,
                    onSubmitted: (v) => submit(context, v),
                  ),
                  if (help != null) Text(help, style: const TextStyle(fontSize: 13, color: Colors.white60)),
                ],
              )
            : TextFormField(
                controller: typed,
                autofocus: true,
                keyboardType: number ? TextInputType.number : TextInputType.text,
                inputFormatters: [if (number) FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(labelText: label, helperText: help, helperMaxLines: 2),
                onChanged: (v) => text = v,
                onEditingComplete: () {}, // continua no campo se não fechar
                onFieldSubmitted: (v) => submit(context, v),
              ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, text.trim()), child: Text(action)),
      ],
    ),
  );
}
