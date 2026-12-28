import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Em que aparelho o app está rodando. Preenchido uma vez, antes da interface.
abstract final class Device {
  static bool isAndroid = false;

  /// Android TV / TV box: sem toque, navegação pelo controle remoto.
  static bool isTv = false;

  /// Celular ou tablet: a tela é o controle.
  static bool get isPhone => isAndroid && !isTv;

  /// Tablet ou emulador de PC: usa o desenho do computador, com toque. Celular
  /// deitado também é largo, mas baixo demais para ele.
  static bool isLarge = false;

  /// Cantos e botões arredondados: onde se toca com o dedo ou se vê de longe.
  static bool get isSoft => isAndroid && !isLarge;

  /// Para os textos: "neste aparelho" ou "neste PC".
  static String get here => isAndroid ? 'neste aparelho' : 'neste PC';

  /// Pasta particular do app no Android (o core guarda tudo nela).
  static String? filesDir;

  static const _channel = MethodChannel('voltz/device');

  static Future<void> init() async {
    if (!Platform.isAndroid) return;
    isAndroid = true;
    final info = await _channel.invokeMapMethod<String, Object?>('info');
    isTv = info?['isTv'] == true;
    final smallest = info?['smallestWidth'];
    isLarge = !isTv && smallest is int && smallest >= 480;
    filesDir = info?['filesDir'] as String?;
  }

  /// Por que o app fechou sozinho da última vez ("faltou memória · 26/12 23:20 ·
  /// 512 MB"), contado pelo Android 11 ou mais novo. `null` se não fechou.
  static Future<String?> lastCrash() async {
    if (!isAndroid) return null;
    try {
      final e = await _channel.invokeMapMethod<String, Object?>('lastCrash');
      if (e == null) return null;
      final at = DateTime.fromMillisecondsSinceEpoch(e['at']! as int);
      String two(int n) => '$n'.padLeft(2, '0');
      return '${e['why']} · ${two(at.day)}/${two(at.month)} ${two(at.hour)}:${two(at.minute)} · ${e['mb']} MB';
    } catch (_) {
      return null;
    }
  }

  /// Player aberto: sempre deitado, virando de lado junto com o celular.
  static Future<void> setLandscape(bool on) => _channel.invokeMethod('landscape', on);
}

/// Tela estreita (celular em pé): menu embaixo e margens menores.
bool isCompact(BuildContext context) => MediaQuery.sizeOf(context).width < 640;

/// O desenho do computador: menu no topo, linhas em vez de cartões. Vale também
/// para tablets e emuladores de PC.
bool isWide(BuildContext context) => !isCompact(context) && (!Device.isAndroid || Device.isLarge);
