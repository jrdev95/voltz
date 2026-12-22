import 'package:material_ui/material_ui.dart';

import '../util/device.dart';

/// Campo de busca, que também aceita um magnet ou link colado.
class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.controller,
    required this.onSubmitted,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final ValueChanged<String> onSubmitted;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  /// TV: o campo abriria o teclado só de o foco passar por ele. Então a busca
  /// é um botão, e o texto é digitado numa janela.
  Future<void> _askOnTv(BuildContext context) async {
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Buscar'),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: controller,
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(hintText: 'Filme, série ou link'),
            onSubmitted: (t) => Navigator.pop(context, t),
          ),
        ),
      ),
    );
    if (text != null) onSubmitted(text);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: controller, builder: (context, _) => _field(context));
  }

  Widget _field(BuildContext context) {
    if (Device.isTv) {
      return FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white.withValues(alpha: 0.14),
          foregroundColor: Colors.white,
          minimumSize: const Size(280, 48),
        ),
        onPressed: () => _askOnTv(context),
        icon: const Icon(Icons.search_rounded),
        label: Text(controller.text.isEmpty ? 'Buscar' : controller.text),
      );
    }
    final desktop = !Device.isAndroid;
    final radius = BorderRadius.circular(desktop ? 8 : 26);
    return TextField(
      controller: controller,
      onSubmitted: onSubmitted,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: TextStyle(fontSize: desktop ? 14 : 15),
      decoration: InputDecoration(
        isDense: desktop,
        hintText: 'Buscar ou colar link',
        hintStyle: const TextStyle(color: Colors.white60),
        filled: true,
        fillColor: const Color(0xD92C2C2C),
        contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: desktop ? 12 : 16),
        border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.4)),
        ),
        prefixIconConstraints: desktop ? const BoxConstraints(minWidth: 40, minHeight: 40) : null,
        suffixIconConstraints: desktop ? const BoxConstraints(minWidth: 40, minHeight: 40) : null,
        prefixIcon: Padding(
          padding: EdgeInsets.only(left: desktop ? 12 : 18, right: 8),
          child: Icon(Icons.search_rounded, size: desktop ? 20 : 24, color: Colors.white60),
        ),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Limpar',
                iconSize: desktop ? 18 : null,
                onPressed: onClear,
                icon: const Icon(Icons.close_rounded),
              ),
      ),
    );
  }
}
