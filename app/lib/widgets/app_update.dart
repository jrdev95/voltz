import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../src/rust/api/update.dart' as api;
import '../util/device.dart';
import 'common.dart';

const _releases = 'https://github.com/jrdev95/voltz/releases/latest';

/// Ao abrir o app: se houver versão nova, oferece. Falha de rede não incomoda
/// ninguém aqui; o botão em Ajustes mostra o erro.
Future<void> offerAppUpdate(BuildContext context) async {
  try {
    final update = await api.checkAppUpdate(manual: false);
    // Já está vendo um título ou um vídeo: fica para a próxima abertura.
    if (update == null || !context.mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    await showAppUpdate(context, update);
  } catch (_) {}
}

/// "Voltz 1.2.0 disponível": o que mudou, "Depois" e "Atualizar agora".
Future<void> showAppUpdate(BuildContext context, api.AppUpdate update) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (context) {
      final theme = Theme.of(context);
      final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
      final mb = (update.sizeBytes.toInt() / (1 << 20)).round();
      return AlertDialog(
        icon: Icon(Icons.system_update_rounded, size: 40, color: theme.colorScheme.primary),
        title: Text('Voltz ${update.version} disponível', textAlign: TextAlign.center),
        scrollable: true,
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
  if (go != true) {
    unawaited(api.snoozeAppUpdate(version: update.version).catchError((Object _) {}));
    return;
  }
  if (!context.mounted) return;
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
  final error = await showDialog<Object>(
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
    return AlertDialog(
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
                  ? 'Se cancelar, o Voltz oferece de novo na próxima vez que abrir.'
                  : Device.isAndroid
                  ? 'Confirme na tela do Android. Se ele pedir, permita instalar apps pelo Voltz. '
                        'O app fecha no fim: é só abrir de novo.'
                  : 'O Voltz vai fechar e abrir de novo sozinho.',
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
