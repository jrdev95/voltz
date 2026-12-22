import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Em que aparelho o app está rodando. Preenchido uma vez, antes da interface.
abstract final class Device {
  static bool isAndroid = false;

  /// Android TV / TV box: sem toque, navegação pelo controle remoto.
  static bool isTv = false;

  /// Pasta particular do app no Android (o core guarda tudo nela).
  static String? filesDir;

  static const _channel = MethodChannel('voltz/device');

  static Future<void> init() async {
    if (!Platform.isAndroid) return;
    isAndroid = true;
    final info = await _channel.invokeMapMethod<String, Object?>('info');
    isTv = info?['isTv'] == true;
    filesDir = info?['filesDir'] as String?;
  }
}

/// Tela estreita (celular em pé): menu embaixo e margens menores.
bool isCompact(BuildContext context) => MediaQuery.sizeOf(context).width < 640;
