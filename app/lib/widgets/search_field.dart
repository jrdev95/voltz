import 'package:material_ui/material_ui.dart';

import '../util/device.dart';
import '../util/look.dart';
import 'look_surface.dart';
import 'voltz_mark.dart';

/// Campo de busca, que também aceita um magnet ou link colado.
class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.controller,
    required this.onSubmitted,
    required this.onChanged,
    required this.onClear,
    this.fill,
  });

  final TextEditingController controller;
  final ValueChanged<String> onSubmitted;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  /// `null` = a cor do visual em uso.
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: controller, builder: (context, _) => _field(context));
  }

  Widget _field(BuildContext context) {
    final desktop = !Device.isAndroid || isWide(context);
    final look = Look.of(context);
    final branded = !desktop && !look.isVoltz;
    final radius = BorderRadius.circular(desktop ? 8 : 28);
    final clear = controller.text.isEmpty
        ? null
        : IconButton(
            tooltip: 'Limpar',
            iconSize: desktop ? 18 : null,
            onPressed: onClear,
            icon: const Icon(Icons.close_rounded),
          );
    final glass = branded && look.kind == AppLook.hyper;
    final input = TextField(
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
        fillColor: glass ? Colors.transparent : fill ?? look.field,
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
          child: branded
              // Sem o Center, o campo estica o símbolo e ele sobe para o canto.
              ? Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: VoltzMark(
                    size: 24,
                    color: look.kind == AppLook.nothing ? Colors.white : look.accent,
                  ),
                )
              : Icon(Icons.search_rounded, size: desktop ? 20 : 24, color: Colors.white60),
        ),
        suffixIcon: branded ? clear ?? Icon(Icons.search_rounded, color: look.muted) : clear,
      ),
    );
    return glass ? LookCard(radius: 28, color: look.field, blur: true, child: input) : input;
  }
}
