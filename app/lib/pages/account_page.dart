import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../player/account_sync.dart';
import '../src/rust/api/account.dart' show LoginCode;
import '../util/app_error.dart';
import '../util/device.dart';
import '../util/fonts.dart';
import '../widgets/common.dart';
import '../widgets/side_nav.dart' show accent;
import '../widgets/voltz_mark.dart';
import '../widgets/voltz_word.dart';

/// Tela de entrar com o Google. [invite]: o convite da primeira abertura, que
/// explica para que serve e pode ser pulado. Sem ele, já pede o código.
Future<void> showAccountLogin(BuildContext context, {bool invite = false}) => Navigator.of(context).push(
  PageRouteBuilder<void>(
    // No convite, o Início aparece por trás.
    opaque: !invite,
    transitionDuration: Motion.medium,
    reverseTransitionDuration: Motion.medium,
    pageBuilder: (_, _, _) => _AccountLoginPage(invite: invite),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  ),
);

enum _Stage { invite, opening, code, syncing, done, failed }

class _AccountLoginPage extends StatefulWidget {
  const _AccountLoginPage({required this.invite});

  final bool invite;

  @override
  State<_AccountLoginPage> createState() => _AccountLoginPageState();
}

class _AccountLoginPageState extends State<_AccountLoginPage> {
  final _account = AccountSync.instance;
  late _Stage _stage = widget.invite ? _Stage.invite : _Stage.opening;
  LoginCode? _code;
  Object? _error;

  @override
  void initState() {
    super.initState();
    widget.invite ? _account.markInvited() : _login();
  }

  @override
  void dispose() {
    if (_stage == _Stage.opening || _stage == _Stage.code) _account.cancelLogin();
    super.dispose();
  }

  Future<void> _login() async {
    setState(() => _stage = _Stage.opening);
    try {
      final code = await _account.startLogin();
      if (!mounted) return _account.cancelLogin();
      setState(() {
        _code = code;
        _stage = _Stage.code;
      });
      // Na TV o código é digitado em outro aparelho.
      if (!Device.isTv) _openBrowser().ignore();
      final ok = await _account.waitLogin();
      if (!ok || !mounted) {
        // Fechou a tela bem na hora em que confirmou: a conta já vale.
        if (ok) _account.sync().ignore();
        return;
      }
      setState(() => _stage = _Stage.syncing);
      await _account.sync();
      if (!mounted) return;
      final failure = _account.error;
      setState(() {
        _error = failure;
        _stage = _Stage.done;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _stage = _Stage.failed;
      });
    }
  }

  Future<void> _openBrowser() async {
    final code = _code;
    final url = Uri.tryParse(code?.url ?? '');
    if (code == null || url == null || !url.isScheme('https')) return;
    await Clipboard.setData(ClipboardData(text: code.code));
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final page = Scaffold(
      backgroundColor: widget.invite ? Colors.transparent : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: Device.isTv ? 620 : 460),
              child: AnimatedSwitcher(
                duration: Motion.medium,
                child: Column(
                  key: ValueKey(_stage),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_stage == _Stage.invite)
                      VoltzWordmark(width: Device.isTv ? 240 : 190)
                    else
                      const VoltzMark(size: 72),
                    SizedBox(height: _stage == _Stage.invite ? 36 : 28),
                    ..._content(context),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!widget.invite) return page;
    // Escurece o bastante para o texto se ler sobre qualquer capa.
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xCC141414), Color(0xE6141414), Color(0xFA141414)],
          stops: [0, 0.45, 1],
        ),
      ),
      child: page,
    );
  }

  List<Widget> _content(BuildContext context) => switch (_stage) {
    _Stage.invite => [
      _title('Continue em qualquer aparelho'),
      _text(
        'Entre com o Google para levar o Continuar assistindo, os addons e os trackers '
        'para o computador, o celular e a TV.',
      ),
      const SizedBox(height: 28),
      _GoogleButton(onTap: _login),
      const SizedBox(height: 10),
      _other('Continuar como convidado', _close),
      const SizedBox(height: 24),
      _small(
        'Fica num arquivo do VoltzCine no seu Google Drive. O app não vê os seus outros arquivos. '
        'Dá para entrar ou sair depois, em Ajustes.',
      ),
    ],
    _Stage.opening => [
      _title('Pedindo um código ao Google…'),
      const SizedBox(height: 12),
      const _Waiting(null),
      const SizedBox(height: 24),
      _other('Cancelar', _close),
    ],
    _Stage.code => [
      _title(Device.isTv ? 'Entre pelo celular' : 'Cole o código no navegador'),
      _text(
        Device.isTv
            ? 'No celular ou no computador, abra este endereço e digite o código:'
            : 'O código já foi copiado. Cole na página que abriu e escolha a sua conta.',
      ),
      const SizedBox(height: 20),
      Text(
        _address(_code!.url),
        textAlign: TextAlign.center,
        style: TextStyle(color: accent, fontSize: Device.isTv ? 28 : 18, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 12),
      _CodeBox(_code!.code),
      const SizedBox(height: 20),
      const _Waiting('Esperando você confirmar'),
      const SizedBox(height: 24),
      if (!Device.isTv) ...[_main('Copiar e abrir de novo', _openBrowser), const SizedBox(height: 8)],
      _other('Cancelar', _close, autofocus: Device.isTv),
    ],
    _Stage.syncing => [
      _title('Conta conectada'),
      _text('Trazendo o que você tem nos outros aparelhos…'),
      const SizedBox(height: 20),
      const _Waiting(null),
    ],
    _Stage.done => [
      _title(_error == null ? 'Tudo pronto' : 'Conta conectada'),
      _text(
        _error == null
            ? 'Este aparelho agora acompanha os outros que estiverem com a mesma conta.'
            : 'Só não deu para sincronizar agora: ${AppError.from(_error!).line}. '
                  'O app tenta de novo sozinho.',
      ),
      const SizedBox(height: 28),
      _main('Começar', _close),
    ],
    _Stage.failed => _failed(),
  };

  List<Widget> _failed() {
    final e = AppError.from(_error!);
    return [
      _title(e.message),
      _text([?e.hint, 'Erro ${e.code}.'].join(' ')),
      if (e.code == 916) ...[const SizedBox(height: 12), _small(e.detail)],
      const SizedBox(height: 28),
      _main('Tentar de novo', _login),
      const SizedBox(height: 8),
      _other('Fechar', _close),
    ];
  }

  /// "google.com/device": é o que a pessoa digita.
  static String _address(String url) =>
      url.replaceFirst(RegExp(r'^https://(www\.)?'), '').replaceFirst(RegExp(r'/$'), '');

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: Colors.white,
        fontSize: Device.isTv ? 34 : 28,
        height: 1.2,
        fontWeight: FontWeight.w800,
      ),
    ),
  );

  Widget _text(String text) => Text(
    text,
    textAlign: TextAlign.center,
    style: TextStyle(color: Colors.white70, fontSize: Device.isTv ? 18 : 15.5, height: 1.5),
  );

  Widget _small(String text) => Text(
    text,
    textAlign: TextAlign.center,
    style: TextStyle(color: Colors.white54, fontSize: Device.isTv ? 14.5 : 13, height: 1.5),
  );

  Widget _main(String label, VoidCallback onTap) => SizedBox(
    width: Device.isTv ? 380 : double.infinity,
    child: FilledButton(autofocus: true, onPressed: onTap, child: Text(label)),
  );

  Widget _other(String label, VoidCallback onTap, {bool autofocus = false}) =>
      TextButton(autofocus: autofocus, onPressed: onTap, child: Text(label));
}

/// O botão do Google segue as regras dele: fundo branco, letra escura e o "G"
/// oficial, que não pode mudar de cor. Por isso, na TV, só o anel mostra o foco.
class _GoogleButton extends StatelessWidget {
  const _GoogleButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: Device.isTv ? 380 : double.infinity,
      height: 52,
      child: FilledButton(
        autofocus: true,
        onPressed: onTap,
        style: ButtonStyle(
          backgroundColor: const WidgetStatePropertyAll(Colors.white),
          foregroundColor: const WidgetStatePropertyAll(Color(0xFF1F1F1F)),
          // O "G" oficial vem com fundo branco: escurecer o botão mostraria o quadrado.
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          textStyle: WidgetStatePropertyAll(appText(size: 16, weight: FontWeight.w600)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            Image.asset(
              'assets/google/g.png',
              height: 22,
              filterQuality: FilterQuality.medium,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
            const Text('Entrar com o Google'),
          ],
        ),
      ),
    );
  }
}

/// O código, grande e fácil de ler de longe.
class _CodeBox extends StatelessWidget {
  const _CodeBox(this.code);

  final String code;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      code,
      style: TextStyle(
        color: Colors.white,
        fontSize: Device.isTv ? 60 : 38,
        fontWeight: FontWeight.w800,
        letterSpacing: Device.isTv ? 8 : 4,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(corner(16)),
      ),
      // Tela estreita: encolhe em vez de quebrar a linha.
      child: FittedBox(fit: BoxFit.scaleDown, child: text),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting(this.label);

  final String? label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 12,
      children: [
        const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        if (label != null)
          Flexible(
            child: Text(label!, style: const TextStyle(color: Colors.white60, fontSize: 14)),
          ),
      ],
    );
  }
}
