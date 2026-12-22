part of 'player_controls.dart';

/// Atalho da faixa de baixo no celular: ícone com o nome ao lado.
class _TouchAction extends StatelessWidget {
  const _TouchAction({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.showLabel,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool showLabel;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final leading = busy
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
          )
        : Icon(icon, size: 24);
    final style = TextButton.styleFrom(
      foregroundColor: Colors.white,
      disabledForegroundColor: Colors.white70,
      minimumSize: const Size.square(48),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    );
    final onPressed = busy ? null : onTap;
    if (!showLabel) {
      return Tooltip(
        message: label,
        child: TextButton(style: style, onPressed: onPressed, child: leading),
      );
    }
    return TextButton.icon(style: style, onPressed: onPressed, icon: leading, label: Text(label));
  }
}
