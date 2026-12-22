import 'package:material_ui/material_ui.dart';

/// Grupo de linhas do celular: nome em cima, linhas juntas num cartão e uma
/// explicação curta embaixo.
class SettingGroup extends StatelessWidget {
  const SettingGroup({super.key, required this.title, this.note, required this.children});

  final String title;
  final String? note;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(color: muted, fontWeight: FontWeight.w700),
            ),
          ),
          // Material: o efeito do toque aparece por cima da cor do cartão.
          Material(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, row) in children.indexed) ...[
                  if (i > 0) Divider(height: 1, indent: 56, color: Colors.white.withValues(alpha: 0.06)),
                  row,
                ],
              ],
            ),
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(note!, style: theme.textTheme.bodySmall?.copyWith(color: muted, height: 1.4)),
            ),
        ],
      ),
    );
  }
}

/// Uma linha: ícone, nome, explicação e, à direita, o valor atual ou a chave.
class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.value,
    this.onTap,
    this.danger = false,
    this.busy = false,
  }) : on = null,
       onChanged = null;

  const SettingRow.toggle({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required bool this.on,
    required ValueChanged<bool> this.onChanged,
  }) : value = null,
       onTap = null,
       danger = false,
       busy = false;

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? value;
  final VoidCallback? onTap;
  final bool danger;
  final bool busy;
  final bool? on;
  final ValueChanged<bool>? onChanged;

  static const _padding = EdgeInsets.symmetric(horizontal: 16, vertical: 4);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final name = Text(
      title,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: danger ? colors.error : Colors.white,
      ),
    );
    final about = subtitle == null
        ? null
        : Text(subtitle!, style: TextStyle(fontSize: 13, height: 1.35, color: colors.onSurfaceVariant));
    final leading = Icon(icon, size: 22, color: danger ? colors.error : Colors.white70);
    if (on != null) {
      // A linha inteira liga e desliga, não só a chave.
      return SwitchListTile(
        contentPadding: _padding,
        secondary: leading,
        title: name,
        subtitle: about,
        value: on!,
        onChanged: onChanged,
      );
    }
    return ListTile(
      contentPadding: _padding,
      minTileHeight: 56,
      leading: leading,
      title: name,
      subtitle: about,
      onTap: busy ? null : onTap,
      trailing: busy
          ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
          : value == null
          ? null
          : ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Text(
                value!,
                textAlign: TextAlign.end,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: colors.primary),
              ),
            ),
    );
  }
}
