import 'dart:io';

import 'package:flutter/widgets.dart';

import '../src/rust/api/app.dart' as core;
import 'frame_pace.dart';

/// Desenha em todas as atualizações do monitor (144 por segundo a 144 Hz, por
/// exemplo). Desligado: metade delas, com metade do uso da placa de vídeo.
final maxFluidity = ValueNotifier(true);

File get _file => File('${core.dataDir()}${Platform.pathSeparator}tela.txt');

/// Lê a escolha guardada (depois do core abrir).
void loadFluidity() {
  try {
    maxFluidity.value = _file.readAsStringSync().trim() != 'equilibrada';
  } on FileSystemException {
    // Primeira vez: o padrão.
  }
}

void setMaxFluidity(bool on) {
  maxFluidity.value = on;
  _file.writeAsString(on ? 'maxima' : 'equilibrada').ignore();
}

/// O Flutter redesenha a janela inteira a cada atualização do monitor enquanto
/// algo se move. No computador, este controle pula algumas: um quadro pulado
/// não entrega nada ao motor, então não usa a placa de vídeo. O vídeo do
/// player não passa por aqui e segue no ritmo dele.
class PacedBinding extends WidgetsFlutterBinding {
  static WidgetsBinding ensureInitialized() {
    if (!_created) PacedBinding();
    return WidgetsBinding.instance;
  }

  PacedBinding() {
    _created = true;
  }

  static bool _created = false;
  static final _desktop = Platform.isWindows || Platform.isLinux;

  Duration? _last;
  bool _skipped = false;

  @override
  void handleBeginFrame(Duration? rawTimeStamp) {
    final last = _last;
    if (_desktop && !maxFluidity.value && rawTimeStamp != null && last != null) {
      final hertz = platformDispatcher.views.firstOrNull?.display.refreshRate ?? 60;
      final since = rawTimeStamp - last;
      if (!since.isNegative && !timeForFrame(since, hertz)) {
        _skipped = true;
        return;
      }
    }
    if (rawTimeStamp != null) _last = rawTimeStamp;
    super.handleBeginFrame(rawTimeStamp);
  }

  @override
  void handleDrawFrame() {
    if (_skipped) {
      // O quadro continua pendente: fica para a próxima atualização.
      _skipped = false;
      platformDispatcher.scheduleFrame();
      return;
    }
    super.handleDrawFrame();
  }
}
