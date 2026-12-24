import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../src/rust/api/app.dart' as core;
import '../src/rust/api/update.dart' as api;
import '../util/device.dart';
import '../util/update_notes.dart';
import '../util/update_schedule.dart';
import 'common.dart';
import 'panel.dart';
import 'side_nav.dart' show accent;
import 'voltz_mark.dart';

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
    builder: (context) => _UpdatePanel(
      title: 'Versão ${update.version}',
      subtitle: 'Você está na ${core.appVersion()}',
      body: _Notes(update.notes),
      footnote:
          '${(update.sizeBytes.toInt() / (1 << 20)).round()} MB. '
          '${_canInstallHere ? 'O app fecha para atualizar; seus dados continuam.' : 'Abre a página de download no navegador; seus dados continuam.'}',
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Depois')),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context, true),
          child: Text(_canInstallHere ? 'Atualizar agora' : 'Baixar'),
        ),
      ],
    ),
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

/// A janela da atualização: uma faixa com a marca em cima, o conteúdo, e os
/// botões numa linha própria. No celular em pé, um painel que sobe de baixo.
class _UpdatePanel extends StatefulWidget {
  const _UpdatePanel({
    required this.title,
    required this.subtitle,
    required this.body,
    required this.footnote,
    required this.actions,
  });

  final String title;
  final String subtitle;
  final Widget body;
  final String footnote;
  final List<Widget> actions;

  @override
  State<_UpdatePanel> createState() => _UpdatePanelState();
}

class _UpdatePanelState extends State<_UpdatePanel> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Controle e teclado: o foco fica nos botões, e as setas rolam as novidades.
  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 120.0,
      LogicalKeyboardKey.arrowUp => -120.0,
      _ => 0.0,
    };
    if (step == 0 || event is KeyUpEvent || !_scroll.hasClients) return KeyEventResult.ignored;
    final position = _scroll.position;
    if (position.maxScrollExtent <= 0) return KeyEventResult.ignored;
    final target = (position.pixels + step).clamp(0.0, position.maxScrollExtent);
    _scroll.animateTo(target, duration: Motion.fast, curve: Motion.curve);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final _UpdatePanel(:title, :subtitle, :body, :footnote, :actions) = widget;
    const muted = TextStyle(fontSize: 13, height: 1.4, color: Colors.white60);
    final header = Row(
      children: [
        Container(
          width: 56,
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFF1A1C19),
            borderRadius: BorderRadius.circular(corner(14)),
            border: Border.all(color: Colors.white10),
          ),
          child: const VoltzMark(size: 36),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.2)),
              Text(
                subtitle,
                style: muted.copyWith(fontSize: 14, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ],
          ),
        ),
      ],
    );
    if (isCompact(context)) {
      return AppPanel(
        title: header,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 20,
          children: [
            body,
            Text(footnote, style: muted),
          ],
        ),
        actions: actions,
      );
    }
    const side = 28.0;
    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: SizedBox(
          width: 540,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: Colors.white.withValues(alpha: 0.04),
                padding: const EdgeInsets.fromLTRB(side, 24, side, 22),
                child: header,
              ),
              const Divider(height: 1, color: Colors.white10),
              // Muitas novidades: só elas rolam, os botões ficam à vista.
              Flexible(
                child: Scrollbar(
                  controller: _scroll,
                  // Na TV não há mouse nem dedo: a barra avisa que tem mais.
                  thumbVisibility: Device.isTv,
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(side, 24, side, 24),
                    child: body,
                  ),
                ),
              ),
              const Divider(height: 1, color: Colors.white10),
              Padding(
                padding: const EdgeInsets.fromLTRB(side, 18, 20, 18),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(child: Text(footnote, style: muted)),
                    const SizedBox(width: 8),
                    ...actions,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// O que mudou, separado por aparelho.
class _Notes extends StatelessWidget {
  const _Notes(this.notes);

  final String notes;

  @override
  Widget build(BuildContext context) {
    final groups = groupNotes(notes);
    if (groups.isEmpty) return const Text('Melhorias e correções.', style: TextStyle(fontSize: 15));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 22,
      children: [
        for (final (device, lines) in groups)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              // Só uma lista, sem aparelho: dispensa o título.
              if (groups.length > 1 || device.isNotEmpty)
                Text(
                  device.isEmpty ? 'Em todos os aparelhos' : device,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white),
                ),
              for (final line in lines)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      margin: const EdgeInsets.only(top: 8, left: 2, right: 13),
                      decoration: const BoxDecoration(color: accent, shape: BoxShape.circle),
                    ),
                    Expanded(
                      child: Text(
                        line,
                        style: const TextStyle(fontSize: 14.5, height: 1.45, color: Colors.white70),
                      ),
                    ),
                  ],
                ),
            ],
          ),
      ],
    );
  }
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
    final percent = (_value * 100).round();
    return _UpdatePanel(
      title: _installing ? 'Instalando' : 'Baixando a atualização',
      subtitle: _installing ? 'Falta pouco' : '$percent%',
      body: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: LinearProgressIndicator(
          value: _installing ? null : _value,
          minHeight: 6,
          color: accent,
          backgroundColor: Colors.white12,
        ),
      ),
      footnote: !_installing
          ? 'Se cancelar, o VoltzCine oferece de novo na próxima vez que abrir.'
          : Device.isAndroid
          ? 'Confirme na tela do Android. Se ele pedir, permita instalar apps pelo VoltzCine. '
                'O app fecha no fim: é só abrir de novo.'
          : 'O VoltzCine vai fechar e abrir de novo sozinho.',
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
