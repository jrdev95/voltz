import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// TV: edita um texto com o campo do próprio Android, em cima do nosso. Com o do
/// Flutter, as setas do controle iam para o app em vez do teclado da TV.
abstract final class TvText {
  static const _channel = MethodChannel('voltz/text');
  static _Editing? _now;

  static bool get open => _now != null;

  /// Abre o teclado sobre [field]. [onClosed] vem sempre, por último, também
  /// depois de [close].
  static void edit(
    BuildContext field, {
    required String text,
    required String hint,
    double radius = 22,
    String kind = 'text',
    bool search = false,
    required ValueChanged<String> onChanged,
    required ValueChanged<String> onSubmitted,
    required VoidCallback onClosed,
  }) {
    close();
    final now = _now = _Editing(field, onChanged, onSubmitted, onClosed);
    _channel.setMethodCallHandler(_onCall);
    final scale = MediaQuery.devicePixelRatioOf(field);
    _channel.invokeMethod<void>('open', {
      ...?now.place(),
      'scale': scale,
      'radius': radius * scale,
      'text': text,
      'hint': hint,
      'kind': kind,
      'search': search,
    }).ignore();
  }

  static void close() {
    if (_now == null) return;
    _channel.invokeMethod<void>('close').ignore();
    _finish();
  }

  static void _finish() {
    final now = _now;
    _now = null;
    now?.follow.cancel();
    now?.onClosed();
  }

  static Future<void> _onCall(MethodCall call) async {
    final now = _now;
    if (now == null) return;
    switch (call.method) {
      case 'changed':
        now.onChanged(call.arguments as String);
      case 'submitted':
        now.onSubmitted(call.arguments as String);
      case 'closed':
        _finish();
    }
  }
}

class _Editing {
  _Editing(this.field, this.onChanged, this.onSubmitted, this.onClosed) {
    // Abrir o teclado pode empurrar o painel: o campo do Android vai junto. E,
    // se a tela fechou, ele não pode ficar sozinho por cima.
    follow = Timer.periodic(const Duration(milliseconds: 150), (_) {
      if (!field.mounted) return TvText.close();
      final before = _last;
      final now = place();
      if (now != null && before != null && now.toString() != before.toString()) {
        TvText._channel.invokeMethod<void>('move', now).ignore();
      }
    });
  }

  final BuildContext field;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClosed;
  late final Timer follow;
  Map<String, double>? _last;

  /// Onde o campo está na tela, em pixels.
  Map<String, double>? place() {
    final box = field.mounted ? field.findRenderObject() : null;
    if (box is! RenderBox || !box.hasSize) return _last;
    final scale = MediaQuery.devicePixelRatioOf(field);
    final at = box.localToGlobal(Offset.zero) * scale;
    return _last = {
      'left': at.dx.roundToDouble(),
      'top': at.dy.roundToDouble(),
      'width': (box.size.width * scale).roundToDouble(),
      'height': (box.size.height * scale).roundToDouble(),
    };
  }
}
