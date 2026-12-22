import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../player/video_prefs.dart';
import '../player/watch_history.dart';
import '../src/rust/api/app.dart' as core;
import '../src/rust/api/settings.dart' as settings;
import '../src/rust/api/sources.dart' as sources;
import '../src/rust/api/update.dart';
import '../util/device.dart';
import '../util/paced_binding.dart';
import '../widgets/app_update.dart';
import '../widgets/common.dart';
import '../widgets/frame_meter.dart';
import '../widgets/panel.dart';
import '../widgets/setting_rows.dart';

part 'settings_mobile.dart';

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
  const SettingsPage({super.key});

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
  bool _probe = sources.getProbeSources();

  @override
  void initState() {
    super.initState();
    _loadStorage();
  }

  @override
  void dispose() {
    for (final c in [_upload, _download, _port, _cacheDir]) {
      c.dispose();
    }
    super.dispose();
  }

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

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await settings.setEngineSettings(settings: _current);
      if (!mounted) return;
      setState(() {
        _saved = settings.getEngineSettings();
        _needsRestart = _needsRestart || result.needsRestart;
      });
      _loadStorage();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.needsRestart
                ? 'Salvo. Limites de velocidade já valem; o resto vale ao reabrir o app.'
                : 'Salvo.',
          ),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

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
      final update = await checkAppUpdate(manual: true);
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

  Future<void> _confirmAndRun(String title, String body, Future<void> Function() action, String done) async {
    final ok = await showPanel<bool>(
      context: context,
      builder: (context) => AppPanel(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Apagar')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await action();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      if (mounted) showFailureToast(context, 'Falha ao apagar', e);
    }
  }

  Future<void> _clear(_DataItem d) => _confirmAndRun(d.question, d.effect, d.action, d.done);

  late final _dataItems = <_DataItem>[
    (
      icon: Icons.history_rounded,
      title: '"Continuar assistindo"',
      subtitle: 'Onde você parou em cada filme e série.',
      question: 'Apagar "Continuar assistindo"?',
      effect: 'A lista da tela inicial fica vazia e os vídeos voltam a começar do início.',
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
      subtitle: 'O que aparece no Painel.',
      question: 'Apagar o registro de sessões?',
      effect: 'O Painel volta a ficar vazio.',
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
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final storage = _storage;
    final numbers = [FilteringTextInputFormatter.digitsOnly];
    return Scaffold(
      body: PageBody(
        children: [
          PageHeader(
            icon: Icons.settings_rounded,
            title: 'Ajustes',
            subtitle: 'Rede, armazenamento, reprodução e privacidade',
            trailing: FilledButton.icon(
              onPressed: _dirty && !_saving ? _save : null,
              icon: _saving
                  ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_rounded),
              label: const Text('Salvar'),
            ),
          ),
          if (_needsRestart)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Card(
                color: theme.colorScheme.tertiaryContainer,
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
          SectionCard(
            icon: Icons.network_check_rounded,
            title: 'Rede',
            subtitle: 'Os limites de velocidade valem na hora, mesmo com vídeo tocando.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AdaptiveRow(
                  children: [
                    TextField(
                      controller: _upload,
                      inputFormatters: numbers,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Limite de envio (KiB/s)',
                        helperText: '0 = sem limite',
                        prefixIcon: Icon(Icons.upload_rounded),
                      ),
                    ),
                    TextField(
                      controller: _download,
                      inputFormatters: numbers,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Limite de download (KiB/s)',
                        helperText: '0 = sem limite (recomendado)',
                        prefixIcon: Icon(Icons.download_rounded),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Enviar ajuda o enxame e quem envia costuma receber mais rápido; '
                  'limite só se a sua internet ficar lenta enquanto assiste.',
                  style: muted,
                ),
                const SizedBox(height: 20),
                Text('Pares por vídeo: ${_peers.round()}', style: theme.textTheme.titleSmall),
                Slider(
                  value: _peers,
                  min: 20,
                  max: 500,
                  divisions: 48,
                  label: '${_peers.round()}',
                  onChanged: (v) => setState(() => _peers = v),
                ),
                Text(
                  'Mais pares = mais reserva para trocar os lentos, mas mais conexões abertas. '
                  'Roteadores simples podem engasgar acima de ~300.',
                  style: muted,
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _utp,
                  onChanged: (v) => setState(() => _utp = v),
                  title: const Text('uTP'),
                  subtitle: const Text(
                    'Conexões também por UDP, preferidas por muitos clientes (qBittorrent).',
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _upnp,
                  onChanged: (v) => setState(() => _upnp = v),
                  title: const Text('Abrir porta no roteador (UPnP)'),
                  subtitle: const Text(
                    'Sem porta aberta, pares atrás de NAT não conseguem se conectar a você.',
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: 260,
                  child: TextField(
                    controller: _port,
                    inputFormatters: numbers,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Porta BitTorrent',
                      helperText: '0 = aleatória; fixe uma se abrir no roteador',
                      prefixIcon: Icon(Icons.router_rounded),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _restoreDefaults,
                    icon: const Icon(Icons.settings_backup_restore_rounded),
                    label: const Text('Restaurar padrão'),
                  ),
                ),
              ],
            ),
          ),
          SectionCard(
            icon: Icons.storage_rounded,
            title: 'Armazenamento',
            subtitle: 'O que é baixado de um vídeo é apagado quando você sai dele.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // No Android o app só pode gravar na pasta dele.
                if (!Device.isAndroid) ...[
                  TextField(
                    controller: _cacheDir,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Pasta do cache',
                      hintText: 'Vazio = pasta do app. Ex.: D:\\Videos',
                      helperText: storage == null
                          ? null
                          : 'O app usa uma subpasta própria (${storage.cacheSubdir}) e só apaga o que está nela.',
                      prefixIcon: const Icon(Icons.folder_rounded),
                      suffixIcon: _cacheDir.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Usar a pasta do app',
                              onPressed: () => setState(() => _cacheDir.clear()),
                              icon: const Icon(Icons.close_rounded),
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Text(
                  Device.isAndroid
                      ? 'Um vídeo 4K pode ocupar vários GB enquanto você assiste; deixe espaço livre no aparelho.'
                      : 'Um vídeo 4K pode ocupar vários GB enquanto você assiste; escolha um disco com espaço.',
                  style: muted,
                ),
                if (storage != null) ...[
                  const SizedBox(height: 12),
                  Text('Em uso agora: ${storage.cachePath}', style: muted),
                  Text('Ocupando: ${_bytes(storage.cacheBytes.toInt())}', style: muted),
                ],
              ],
            ),
          ),
          SectionCard(
            icon: Icons.play_circle_outline_rounded,
            title: 'Reprodução',
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _preferPt,
                  onChanged: _setPreferPt,
                  title: const Text('Dublado / PT-BR primeiro'),
                  subtitle: const Text(
                    'Põe os lançamentos com áudio em português no topo e começa no áudio em português.',
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _probe,
                  onChanged: _setProbe,
                  title: const Text('Verificar fontes nos trackers'),
                  subtitle: const Text('Consulta os seeders reais de cada torrent antes de você escolher.'),
                ),
              ],
            ),
          ),
          SectionCard(
            icon: Icons.privacy_tip_outlined,
            title: 'Privacidade e dados',
            subtitle: Device.isAndroid
                ? 'Tudo isto fica só neste aparelho.'
                : 'Tudo isto fica só neste computador.',
            child: Column(
              children: [
                for (final d in _dataItems)
                  _DataRow(icon: d.icon, title: d.title, subtitle: d.subtitle, onClear: () => _clear(d)),
              ],
            ),
          ),
          SectionCard(
            icon: Icons.info_outline_rounded,
            title: 'Sobre',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Voltz ${core.appVersion()}', style: theme.textTheme.titleSmall)),
                    OutlinedButton.icon(
                      onPressed: _checkingUpdate ? null : _checkUpdate,
                      icon: const Icon(Icons.system_update_rounded, size: 18),
                      label: Text(_checkingUpdate ? 'Procurando…' : 'Procurar atualização'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (!Device.isAndroid)
                  ValueListenableBuilder(
                    valueListenable: maxFluidity,
                    builder: (context, on, _) => SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: on,
                      onChanged: setMaxFluidity,
                      title: const Text('Fluidez máxima'),
                      subtitle: const Text(
                        'Em monitores acima de 100 Hz, desenha em todas as atualizações da tela. '
                        'Usa cerca do dobro da placa de vídeo ao rolar e passar o mouse.',
                      ),
                    ),
                  ),
                ValueListenableBuilder(
                  valueListenable: showFrameMeter,
                  builder: (context, on, _) => SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: on,
                    onChanged: (v) => showFrameMeter.value = v,
                    title: const Text('Medidor de desempenho'),
                    subtitle: const Text(
                      'Mostra num canto da tela o tempo de cada quadro, até fechar o app.',
                    ),
                  ),
                ),
                if (storage != null)
                  Row(
                    children: [
                      Expanded(child: Text('Dados do app: ${storage.dataDir}', style: muted)),
                      if (!Device.isAndroid)
                        TextButton.icon(
                          onPressed: () => _openFolder(storage.dataDir),
                          icon: const Icon(Icons.folder_open_rounded, size: 18),
                          label: const Text('Abrir pasta'),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _bytes(int b) {
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  if (b < 1024 * 1024 * 1024) return '${(b / (1024 * 1024)).toStringAsFixed(0)} MB';
  return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} GB';
}

class _DataRow extends StatelessWidget {
  const _DataRow({required this.icon, required this.title, required this.subtitle, required this.onClear});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: OutlinedButton(onPressed: onClear, child: const Text('Apagar')),
    );
  }
}
