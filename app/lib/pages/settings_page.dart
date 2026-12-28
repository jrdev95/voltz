import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../player/account_sync.dart';
import '../player/video_prefs.dart';
import '../player/watch_history.dart';
import '../src/rust/api/app.dart' as core;
import '../src/rust/api/settings.dart' as settings;
import '../src/rust/api/sources.dart' as sources;
import '../src/rust/api/update.dart';
import '../util/app_error.dart';
import '../util/device.dart';
import '../util/look.dart';
import '../util/paced_binding.dart';
import '../util/update_schedule.dart';
import '../widgets/app_update.dart';
import '../widgets/common.dart';
import '../widgets/frame_meter.dart';
import '../widgets/desk_rows.dart';
import '../widgets/focus_tile.dart';
import '../widgets/panel.dart';
import '../widgets/setting_rows.dart';
import 'account_page.dart';
import 'dashboard_page.dart';
import 'trackers_page.dart';
import '../widgets/tv_nav.dart';

part 'settings_desktop.dart';
part 'settings_edits.dart';
part 'settings_mobile.dart';
part 'settings_tv.dart';

/// Um dado que a pessoa pode apagar.
typedef _DataItem = ({
  IconData icon,
  String title,
  String subtitle,
  String question,
  String effect,
  Future<void> Function() action,
  String done,
});

/// Ajustes: rede (limites, uTP, UPnP, porta, pares), armazenamento (pasta do
/// cache), reprodução, privacidade e dados, e informações do app.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.onReloadCatalogs});

  /// TV e computador: lá não há o botão de recarregar da tela inicial.
  final VoidCallback? onReloadCatalogs;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late settings.EngineSettings _saved = settings.getEngineSettings();
  late final _upload = TextEditingController(text: '${_saved.uploadLimitKib}');
  late final _download = TextEditingController(text: '${_saved.downloadLimitKib}');
  late final _port = TextEditingController(text: '${_saved.listenPort}');
  late final _cacheDir = TextEditingController(text: _saved.cacheDir);
  late bool _utp = _saved.utp;
  late bool _upnp = _saved.upnp;
  late double _peers = _saved.peerLimit.toDouble();

  bool _saving = false;
  bool _needsRestart = false;
  String? _error;
  settings.StorageInfo? _storage;

  bool _preferPt = VideoPrefs.load().preferPtAudio;
  bool _skipIntros = VideoPrefs.load().skipIntros;
  bool _probe = sources.getProbeSources();

  @override
  void initState() {
    super.initState();
    _loadStorage();
    Device.lastCrash().then((v) {
      if (mounted) setState(() => _lastCrash = v);
    });
    _account.addListener(_onAccount);
  }

  @override
  void dispose() {
    _account.removeListener(_onAccount);
    for (final c in [_upload, _download, _port, _cacheDir]) {
      c.dispose();
    }
    super.dispose();
  }

  final _account = AccountSync.instance;
  String? _lastCrash;

  /// Sincronizou: as preferências podem ter vindo de outro aparelho.
  void _onAccount() {
    if (!mounted) return;
    final prefs = VideoPrefs.load();
    setState(() {
      _preferPt = prefs.preferPtAudio;
      _skipIntros = prefs.skipIntros;
    });
  }

  static const _accountAbout =
      'Leva o Continuar assistindo, os addons e os trackers de um aparelho para o outro.';

  String get _syncStatus {
    if (_account.syncing) return 'Sincronizando…';
    final failure = _account.error;
    if (failure != null) return AppError.from(failure).line;
    final last = _account.lastSync;
    if (last == null) return 'Ainda não sincronizou';
    final ago = DateTime.now().difference(last);
    if (ago.inMinutes < 1) return 'Última vez agora há pouco';
    if (ago.inHours < 1) return 'Última vez há ${ago.inMinutes} min';
    if (ago.inDays < 1) return 'Última vez há ${ago.inHours} h';
    return 'Última vez há ${ago.inDays} ${ago.inDays == 1 ? 'dia' : 'dias'}';
  }

  void _signIn() => showAccountLogin(context);

  void _signOut() => _confirmAndRun(
    'Sair da conta neste aparelho?',
    'O que já está aqui continua, mas para de acompanhar os outros. Eles seguem conectados.',
    _account.logout,
    'Conta desconectada deste aparelho.',
    confirm: 'Sair',
  );

  /// Com conta, o histórico deixa de ser só deste aparelho.
  String _dataAbout(String here) => _account.signedIn
      ? 'Apagar o Continuar assistindo vale para todos os aparelhos da conta. O resto fica só $here.'
      : 'Tudo isto fica só $here.';

  Future<void> _loadStorage() async {
    try {
      final info = await settings.storageInfo();
      if (mounted) setState(() => _storage = info);
    } catch (_) {
      // Só informativo.
    }
  }

  int _int(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  settings.EngineSettings get _current => settings.EngineSettings(
    uploadLimitKib: _int(_upload),
    downloadLimitKib: _int(_download),
    utp: _utp,
    upnp: _upnp,
    listenPort: _int(_port),
    peerLimit: _peers.round(),
    cacheDir: _cacheDir.text.trim(),
  );

  bool get _dirty => !_same(_current, _saved);

  static bool _same(settings.EngineSettings a, settings.EngineSettings b) =>
      a.uploadLimitKib == b.uploadLimitKib &&
      a.downloadLimitKib == b.downloadLimitKib &&
      a.utp == b.utp &&
      a.upnp == b.upnp &&
      a.listenPort == b.listenPort &&
      a.peerLimit == b.peerLimit &&
      a.cacheDir == b.cacheDir;

  /// Celular: muda e já salva.
  void _change(VoidCallback change) {
    setState(change);
    _autoSave();
  }

  /// Salva sem botão. O que mudar durante a gravação é salvo em seguida; se
  /// falhar, a tela volta ao que está valendo de fato.
  Future<void> _autoSave() async {
    if (_saving) return;
    _saving = true;
    setState(() => _error = null);
    try {
      while (mounted && _dirty) {
        final result = await settings.setEngineSettings(settings: _current);
        // O core pode corrigir um valor; só mostra o corrigido se nada mudou enquanto isso.
        final sent = settings.getEngineSettings();
        if (!mounted) return;
        final stuck = _same(sent, _saved);
        setState(() {
          _saved = sent;
          _needsRestart = _needsRestart || result.needsRestart;
        });
        if (stuck) break;
      }
      if (mounted && _dirty) setState(() => _show(_saved));
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _show(_saved);
        });
      }
    } finally {
      _saving = false;
      if (mounted) _loadStorage();
    }
  }

  void _setPreferPt(bool v) {
    setState(() => _preferPt = v);
    VideoPrefs.load().copyWith(preferPtAudio: v).save();
  }

  void _setSkipIntros(bool v) {
    setState(() => _skipIntros = v);
    VideoPrefs.load().copyWith(skipIntros: v).save();
  }

  /// Quem ajuda é citado, e a pessoa sabe para onde vai a pergunta.
  static const _skipAbout =
      'Botão nas séries que tiverem. Pergunta os tempos do episódio a theintrodb.org e introdb.app';

  Future<void> _setProbe(bool v) async {
    setState(() => _probe = v);
    try {
      await sources.setProbeSources(enabled: v);
    } catch (_) {
      if (mounted) setState(() => _probe = !v);
    }
  }

  bool _checkingUpdate = false;

  Future<void> _checkUpdate() async {
    setState(() => _checkingUpdate = true);
    try {
      final update = await checkAppUpdate();
      if (!mounted) return;
      if (update == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Você já está na versão mais nova.')));
      } else {
        await showAppUpdate(context, update);
      }
    } catch (e) {
      if (mounted) showFailureToast(context, 'Falha ao procurar atualização', e);
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  void _restoreDefaults() {
    setState(() => _show(settings.defaultEngineSettings()));
  }

  /// Põe estes valores nos campos.
  void _show(settings.EngineSettings s) {
    _upload.text = '${s.uploadLimitKib}';
    _download.text = '${s.downloadLimitKib}';
    _port.text = '${s.listenPort}';
    _cacheDir.text = s.cacheDir;
    _utp = s.utp;
    _upnp = s.upnp;
    _peers = s.peerLimit.toDouble();
  }

  Future<void> _confirmAndRun(
    String title,
    String body,
    Future<void> Function() action,
    String done, {
    String confirm = 'Apagar',
  }) async {
    final ok = await showPanel<bool>(
      context: context,
      builder: (context) => AppPanel(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(confirm)),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await action();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      if (mounted) showFailureToast(context, 'Falha ao ${confirm.toLowerCase()}', e);
    }
  }

  Future<void> _clear(_DataItem d) => _confirmAndRun(d.question, d.effect, d.action, d.done);

  late final _dataItems = <_DataItem>[
    (
      icon: Icons.history_rounded,
      title: '"Continuar assistindo"',
      subtitle: 'Onde você parou e os episódios marcados como vistos.',
      question: 'Apagar "Continuar assistindo"?',
      effect: 'A lista da tela inicial fica vazia, os vídeos voltam a começar do início e as marcas de visto somem.',
      action: () async => WatchHistory.instance.clear(),
      done: '"Continuar assistindo" apagado.',
    ),
    (
      icon: Icons.auto_awesome_rounded,
      title: 'Histórico das fontes',
      subtitle: 'Velocidade, espera e travamentos de cada torrent (usado na nota).',
      question: 'Apagar o histórico das fontes?',
      effect: 'A nota das fontes volta a usar só os trackers e o que o addon informa.',
      action: settings.clearSourceHistory,
      done: 'Histórico das fontes apagado.',
    ),
    (
      icon: Icons.hub_outlined,
      title: 'Pares guardados',
      subtitle: 'Pares que já funcionaram, tentados primeiro ao reabrir um torrent.',
      question: 'Apagar os pares guardados?',
      effect: 'Reabrir um vídeo pode demorar um pouco mais até achar pares de novo.',
      action: settings.clearPeerCache,
      done: 'Pares guardados apagados.',
    ),
    (
      icon: Icons.insights_rounded,
      title: 'Registro de sessões',
      subtitle: 'O que aparece ${Device.isPhone && !isWide(context) ? 'no Painel' : 'em Estatísticas'}.',
      question: 'Apagar o registro de sessões?',
      effect: 'As estatísticas voltam a ficar vazias.',
      action: settings.clearSessionLog,
      done: 'Registro de sessões apagado.',
    ),
  ];

  Future<void> _openFolder(String path) async {
    final ok = await launchUrl(Uri.file(path));
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Não foi possível abrir $path')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isCompact(context)) return _MobileSettings(this);
    if (Device.isTv) return _TvSettings(this);
    return isWide(context) ? _DesktopSettings(this) : _MobileSettings(this);
  }

  // Seção aberta no computador e na TV.
  String _open = 'Reprodução';

  void _openSection(String title) => setState(() => _open = title);

  /// Enquanto a barra é arrastada; ao soltar, salva.
  void _previewPeers(double v) => setState(() => _peers = v);

  List<Widget> _notices(BuildContext context) => [
    if (_needsRestart)
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Card(
          color: Colors.white.withValues(alpha: 0.1),
          child: const ListTile(
            leading: Icon(Icons.restart_alt_rounded),
            title: Text('Reabra o app para aplicar tudo'),
            subtitle: Text('Porta, uTP, UPnP, pares por vídeo e pasta do cache valem ao reabrir.'),
          ),
        ),
      ),
    if (_error != null)
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: FailureCard(title: 'Não foi salvo', error: _error!),
      ),
  ];
}

String _bytes(int b) {
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  if (b < 1024 * 1024 * 1024) return '${(b / (1024 * 1024)).toStringAsFixed(0)} MB';
  return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} GB';
}
