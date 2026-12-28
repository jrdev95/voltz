import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import 'look.dart';

final _base = Typography.material2021(platform: defaultTargetPlatform).white.labelLarge!;

/// Texto de botões e avisos, na mesma fonte do resto do app. O estilo de um botão
/// substitui o do tema em vez de somar: sem dizer a fonte, o Linux usa a do sistema.
TextStyle appText({double? size, FontWeight? weight, Color? color}) => TextStyle(
  fontFamily: appLook.value.font ?? _base.fontFamily,
  fontFamilyFallback: _base.fontFamilyFallback,
  fontSize: size,
  fontWeight: weight,
  color: color,
);
