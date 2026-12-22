import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../src/rust/api/app.dart' as core;
import '../src/rust/api/update.dart' as api;
import '../util/device.dart';
import '../util/update_schedule.dart';
import 'common.dart';
import 'panel.dart';

const _releases = 'https://github.com/jrdev95/voltz/releases/latest';

/// A escolha em Ajustes > Sobre.
final updateMode = ValueNotifier(UpdateMode.open);

File get _modeFile => File('${core.dataDir()}${Platform.pathSeparator}atualizacoes.txt');

/// Lê a escolha guardada (depois do core abrir).
void loadUpdateMode() {
  try {
    updateMode.value = UpdateMode.parse(_modeFile.readAsStringSync());
  } on FileSystemException {
    // Primeira vez: o padrão.
  }
}

/// Mostra as opções e guarda a escolhida.
Future<void> pickUpdateMode(BuildContext context) async {
  final picked = await showOptions<UpdateMode>(
    context,
    title: 'Procurar atualizações',
    options: [for (final m in UpdateMode.values) AppOption(m, m.label, selected: m == updateMode.value)],
  );
  if (picked != null) setUpdateMode(picked);
}

void setUpdateMode(UpdateMode mode) {
  updateMode.value = mode;
  _modeFile.writeAsString(mode.id).ignore();
}

// Já há um aviso ou uma atualização na tela (daqui ou de Ajustes).
bool _busy = false;

// O último "Depois", enquanto o app está na memória.
String? _refused;
DateTime? _refusedAt;

/// Procura versão nova sozinho, conforme [updateMode], e mostra o aviso.
///
/// No Android, "abrir o app" quase sempre só o traz de volta da memória: por
/// isso também procura quando ele volta à tela. Sem rede, tenta de novo
/// calado; o erro só aparece para quem usa o botão em Ajustes.
class AppUpdateWatcher with WidgetsBindingObserver {
  AppUpdateWatcher(this.context) {
    WidgetsBinding.instance.addObserver(this);
    // Depois da animação de abertura.
    _next = Timer(const Duration(seconds: 3), () => _maybeCheck(UpdateMoment.start));
    _running = Timer.periodic(const Duration(minutes: 30), (_) => _maybeCheck(UpdateMoment.running));
  }

  /// O da tela principal: o aviso só aparece com ela à frente.
  final BuildContext context;

  static const _retries = [Duration(seconds: 15), Duration(minutes: 1), Duration(minutes: 5)];

  Timer? _next; // a primeira procura, ou a nova tentativa
  Timer? _waiting; // achou, mas há um título ou vídeo aberto
  late final Timer _running;
  DateTime? _lastOk;
  bool _checking = false;
  bool _wasHidden = false;

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _next?.cancel();
    _waiting?.cancel();
    _running.cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // `inactive` é só perder o foco (outra janela, barra de status).
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) _wasHidden = true;
    if (state != AppLifecycleState.resumed || !_wasHidden) return;
    _wasHidden = false;
    _maybeCheck(UpdateMoment.resume);
  }

  static Duration? _since(DateTime? t) => t == null ? null : DateTime.now().difference(t);

  void _maybeCheck(UpdateMoment moment) {
    if (_checking || _busy || !shouldCheckUpdate(updateMode.value, moment, _since(_lastOk))) return;
    _check(0);
  }

  Future<void> _check(int attempt) async {
    _next?.cancel();
    _checking = true;
    try {
      final update = await api.checkAppUpdate();
      _lastOk = DateTime.now();
      if (update != null) _offer(update);
    } catch (_) {
      if (context.mounted && attempt < _retries.length) {
        _next = Timer(_retries[attempt], () {
          if (!_checking && !_busy && updateMode.value != UpdateMode.manual) _check(attempt + 1);
        });
      }
    } finally {
      _checking = false;
    }
  }

  void _offer(api.AppUpdate update) {
    _waiting?.cancel();
    if (_tryShow(update)) return;
    // Não interrompe um vídeo: avisa quando a pessoa voltar à tela principal.
    _waiting = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_tryShow(update)) t.cancel();
    });
  }

  /// `false` se ainda precisa esperar.
  bool _tryShow(api.AppUpdate update) {
    if (!context.mounted) return true;
    if (!shouldOffer(update.version, refused: _refused, sinceRefused: _since(_refusedAt))) return true;
    if (_busy || !(ModalRoute.of(context)?.isCurrent ?? false)) return false;
    showAppUpdate(context, update).ignore();
    return true;
  }
}

/// "Voltz 1.2.0 disponível": o que mudou, "Depois" e "Atualizar agora".
Future<void> showAppUpdate(BuildContext context, api.AppUpdate update) async {
  if (_busy) return;
  _busy = true;
  try {
    await _showAppUpdate(context, update);
  } finally {
    _busy = false;
  }
}

Future<void> _showAppUpdate(BuildContext context, api.AppUpdate update) async {
  final go = await showPanel<bool>(
    context: context,
    builder: (context) {
      final theme = Theme.of(context);
      final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
      final mb = (update.sizeBytes.toInt() / (1 << 20)).round();
      return AppPanel(
        icon: Icon(Icons.system_update_rounded, size: 40, color: theme.colorScheme.primary),
        title: Text('Voltz Cine ${update.version} disponível', textAlign: TextAlign.center),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (update.notes.trim().isNotEmpty) ...[
                Text(update.notes.trim(), style: theme.textTheme.bodyMedium?.copyWith(height: 1.5)),
                const SizedBox(height: 16),
              ],
              Text('$mb MB. O app fecha para atualizar; seus dados continuam.', style: muted),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Depois')),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Atualizar agora'),
          ),
        ],
      );
    },
  );
  // Vale também para quem começa e cancela.
  _refused = update.version;
  _refusedAt = DateTime.now();
  if (go != true || !context.mounted) return;
  if (!_canInstallHere) {
    // Linux e versão portátil: o pacote se instala por fora.
    await launchUrl(Uri.parse(_releases), mode: LaunchMode.externalApplication);
    return;
  }
  await _run(context);
}

/// Android sempre; Windows só quando veio do instalador (que põe o
/// desinstalador ao lado do app).
bool get _canInstallHere =>
    Platform.isAndroid ||
    Platform.isWindows && File('${File(Platform.resolvedExecutable).parent.path}\\unins000.exe').existsSync();

Future<void> _run(BuildContext context) async {
  final error = await showPanel<Object>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _Progress(),
  );
  if (error == null || !context.mounted) return;
  if (await showFailure(context, 'Falha ao atualizar', error) && context.mounted) await _run(context);
}

/// Baixa mostrando o andamento e chama a instalação. Fecha devolvendo a falha,
/// ou nada se a pessoa desistiu.
class _Progress extends StatefulWidget {
  const _Progress();

  @override
  State<_Progress> createState() => _ProgressState();
}

class _ProgressState extends State<_Progress> {
  static const _channel = MethodChannel('voltz/update');

  Timer? _poll;
  double _value = 0;
  bool _installing = false;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      _close(call.method == 'failed' ? '${call.arguments}' : null);
    });
    _poll = Timer.periodic(const Duration(milliseconds: 300), (_) {
      setState(() => _value = api.appUpdateProgress());
    });
    _start();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  void _close(Object? error) {
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.pop(context, error);
  }

  Future<void> _start() async {
    try {
      final path = await api.downloadAppUpdate();
      if (!mounted) return; // cancelou durante o download
      setState(() => _installing = true);
      if (Platform.isAndroid) {
        await _channel.invokeMethod<void>('install', path);
      } else {
        // O instalador espera este app fechar e o abre de novo no fim.
        await Process.start(path, const [
          '/SILENT',
          '/NORESTART',
          '/RELAUNCH=1',
        ], mode: ProcessStartMode.detached);
        exit(0);
      }
    } on PlatformException catch (e) {
      _close('instalação recusada: ${e.message}');
    } catch (e) {
      _close(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final percent = (_value * 100).round();
    return AppPanel(
      title: Text(_installing ? 'Instalando…' : 'Baixando a atualização… $percent%'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(value: _installing ? null : _value, minHeight: 8),
            ),
            const SizedBox(height: 16),
            Text(
              !_installing
                  ? 'Se cancelar, o Voltz Cine oferece de novo na próxima vez que abrir.'
                  : Device.isAndroid
                  ? 'Confirme na tela do Android. Se ele pedir, permita instalar apps pelo Voltz Cine. '
                        'O app fecha no fim: é só abrir de novo.'
                  : 'O Voltz Cine vai fechar e abrir de novo sozinho.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context),
          child: Text(_installing ? 'Fechar' : 'Cancelar'),
        ),
      ],
    );
  }
}
