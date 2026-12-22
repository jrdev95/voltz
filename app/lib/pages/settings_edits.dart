part of 'settings_page.dart';

/// "Sem limite", "512 KB/s" ou "2 MB/s".
String _speed(int kib) => kib == 0
    ? 'Sem limite'
    : kib % 1024 == 0
    ? '${kib ~/ 1024} MB/s'
    : '$kib KB/s';

/// Opções de limite, em KB/s. 0 = sem limite.
const _speedChoices = [0, 256, 512, 1024, 2048, 5120, 10240];

/// Janelas em que se escolhe um valor; cada uma já salva.
extension _SettingsEdits on _SettingsPageState {
  Future<void> _pickSpeed(BuildContext context, String title, TextEditingController field) async {
    final now = _int(field);
    final picked = await showOptions<int>(
      context,
      title: title,
      options: [
        for (final v in _speedChoices) AppOption(v, _speed(v), selected: v == now),
        AppOption(
          -1,
          _speedChoices.contains(now) ? 'Outro valor…' : 'Outro valor (${_speed(now)})',
          selected: !_speedChoices.contains(now),
        ),
      ],
    );
    if (picked == null) return;
    if (picked >= 0) return _change(() => field.text = '$picked');
    if (context.mounted) await _typeSpeed(context, title, field);
  }

  Future<void> _typeSpeed(BuildContext context, String title, TextEditingController field) async {
    final typed = await _askText(
      context,
      title: title,
      label: 'KB por segundo',
      initial: field.text,
      number: true,
    );
    if (typed != null) _change(() => field.text = '${int.tryParse(typed) ?? 0}');
  }

  Future<void> _pickPeers(BuildContext context) async {
    var peers = _peers;
    final picked = await showPanel<double>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => AppPanel(
          title: Text('Pares por vídeo: ${peers.round()}'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Mais pares dão mais reserva para trocar os lentos, mas abrem mais conexões. '
                'Roteadores simples podem engasgar acima de 300.',
              ),
              const SizedBox(height: 16),
              Slider(
                value: peers,
                min: 20,
                max: 500,
                divisions: 48,
                onChanged: (v) => setSheet(() => peers = v),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(context, peers), child: const Text('Usar')),
          ],
        ),
      ),
    );
    if (picked != null) _change(() => _peers = picked);
  }

  Future<void> _editPort(BuildContext context) async {
    final typed = await _askText(
      context,
      title: 'Porta BitTorrent',
      label: 'Porta (0 = aleatória)',
      help: 'Fixe uma só se você abriu essa porta no roteador.',
      initial: _port.text,
      number: true,
    );
    if (typed != null) _change(() => _port.text = '${int.tryParse(typed) ?? 0}');
  }

  Future<void> _editFolder(BuildContext context) async {
    final typed = await _askText(
      context,
      title: 'Pasta do cache',
      label: r'Vazio = pasta do app. Ex.: D:\Videos',
      help: 'O app usa uma subpasta própria e só apaga o que está nela.',
      initial: _cacheDir.text,
    );
    if (typed != null) _change(() => _cacheDir.text = typed);
  }

  Future<void> _confirmRestore(BuildContext context) async {
    final ok = await showPanel<bool>(
      context: context,
      builder: (context) => AppPanel(
        title: const Text('Restaurar os ajustes de rede?'),
        content: const Text('Limites, pares, uTP, porta e pasta do cache voltam ao padrão.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Restaurar')),
        ],
      ),
    );
    if (ok != true) return;
    _restoreDefaults();
    await _autoSave();
  }
}
