import 'package:material_ui/material_ui.dart';

import '../util/fonts.dart';

// As linhas dos Ajustes no computador: nome e explicação à esquerda, controle à
// direita, sempre com a mesma altura e o mesmo traço embaixo.

/// Nome de um grupo de linhas.
class DeskGroup extends StatelessWidget {
  const DeskGroup(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Um ajuste: nome e explicação à esquerda, controle à direita.
class DeskRow extends StatelessWidget {
  const DeskRow({
    super.key,
    required this.title,
    this.about = '',
    this.aboutLines,
    required this.control,
    this.leading,
  });

  final String title;
  final String about;
  final int? aboutLines;
  final Widget control;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 72),
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.07))),
      ),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 14)],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                if (about.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    about,
                    maxLines: aboutLines,
                    overflow: aboutLines == null ? null : TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, height: 1.35, color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 32),
          control,
        ],
      ),
    );
  }
}

/// A aparência comum do valor que se clica para mudar.
class DeskValueBox extends StatelessWidget {
  const DeskValueBox({super.key, required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 36,
      padding: EdgeInsets.only(left: 14, right: icon == null ? 14 : 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          if (icon != null) Icon(icon, size: 18, color: Colors.white70),
        ],
      ),
    );
  }
}

class DeskValueButton extends StatelessWidget {
  const DeskValueButton({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      style: TextButton.styleFrom(
        backgroundColor: Colors.white.withValues(alpha: 0.08),
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        textStyle: appText(size: 14, weight: FontWeight.w600),
      ),
      onPressed: onPressed,
      child: Text(label),
    );
  }
}

/// Um número ou valor que só se lê.
class DeskValue extends StatelessWidget {
  const DeskValue(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      fontFeatures: [FontFeature.tabularFigures()],
    ),
  );
}
