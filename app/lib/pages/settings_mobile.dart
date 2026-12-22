part of 'settings_page.dart';

/// Ajustes no celular em pé: linhas curtas com o valor à vista. Cada escolha
/// abre um painel embaixo e é salva na hora, sem botão "Salvar".
class _MobileSettings extends StatelessWidget {
  const _MobileSettings(this.page);

  final _SettingsPageState page;

  /// "Sem limite", "512 KB/s" ou "2 MB/s".
  static String _speed(int kib) => kib == 0
      ? 'Sem limite'
      : kib % 1024 == 0
      ? '${kib ~/ 1024} MB/s'
      : '$kib KB/s';

  @override
  Widget build(BuildContext context) {
    final storage = page._storage;
    final theme = Theme.of(context);
    return Scaffold(
      body: PageBody(
        children: [
          const PageHeader(
            icon: Icons.settings_rounded,
            title: 'Ajustes',
            subtitle: 'As mudanças são salvas na hora',
          ),
          if (page._needsRestart)
            Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Material(
                color: theme.colorScheme.tertiaryContainer,
                borderRadius: BorderRadius.circular(20),
                child: const ListTile(
                  leading: Icon(Icons.restart_alt_rounded),
                  title: Text('Feche e abra o app para aplicar tudo'),
                  subtitle: Text('Só os limites de velocidade já estão valendo.'),
                ),
              ),
            ),
          if (page._error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: FailureCard(title: 'Não foi salvo', error: page._error!),
            ),
          SettingGroup(
            title: 'Reprodução',
            note: Device.isPhone ? 'No vídeo, dois toques nos lados pulam 10 s, e no meio pausam.' : null,
            children: [
              SettingRow.toggle(
                icon: Icons.record_voice_over_rounded,
                title: 'Português primeiro',
                subtitle: 'Fontes dubladas no topo e áudio em português ao começar',
                on: page._preferPt,
                onChanged: page._setPreferPt,
              ),
              SettingRow.toggle(
                icon: Icons.fact_check_rounded,
                title: 'Verificar fontes',
                subtitle: 'Consulta nos trackers os seeders reais de cada fonte',
                on: page._probe,
                onChanged: page._setProbe,
              ),
            ],
          ),
          SettingGroup(
            title: 'Rede',
            note: 'Enviar ajuda você a receber mais rápido. Limite só se a internet ficar lenta.',
            children: [
              SettingRow(
                icon: Icons.download_rounded,
                title: 'Limite de download',
                value: _speed(page._saved.downloadLimitKib),
                onTap: () => _pickSpeed(context, 'Limite de download', page._download),
              ),
              SettingRow(
                icon: Icons.upload_rounded,
                title: 'Limite de envio',
                value: _speed(page._saved.uploadLimitKib),
                onTap: () => _pickSpeed(context, 'Limite de envio', page._upload),
              ),
              SettingRow(
                icon: Icons.groups_rounded,
                title: 'Pares por vídeo',
                value: '${page._peers.round()}',
                onTap: () => _pickPeers(context),
              ),
              SettingRow.toggle(
                icon: Icons.swap_calls_rounded,
                title: 'uTP',
                subtitle: 'Conecta também por UDP, usado por muitos programas de torrent',
                on: page._utp,
                onChanged: (v) => page._change(() => page._utp = v),
              ),
              SettingRow.toggle(
                icon: Icons.router_rounded,
                title: 'Abrir porta no roteador',
                subtitle: 'Mais pares conseguem se conectar a você (UPnP)',
                on: page._upnp,
                onChanged: (v) => page._change(() => page._upnp = v),
              ),
              SettingRow(
                icon: Icons.settings_ethernet_rounded,
                title: 'Porta BitTorrent',
                value: page._saved.listenPort == 0 ? 'Aleatória' : '${page._saved.listenPort}',
                onTap: () => _editPort(context),
              ),
              SettingRow(
                icon: Icons.settings_backup_restore_rounded,
                title: 'Restaurar padrão',
                onTap: () => _confirmRestore(context),
              ),
            ],
          ),
          SettingGroup(
            title: 'Armazenamento',
            note:
                'O que é baixado de um vídeo é apagado quando você sai dele. '
                'Um vídeo 4K pode ocupar vários GB enquanto toca.',
            children: [
              SettingRow(
                icon: Icons.sd_storage_rounded,
                title: 'Ocupado agora',
                value: storage == null ? '…' : _bytes(storage.cacheBytes.toInt()),
                onTap: page._loadStorage,
              ),
              // No Android o app só pode gravar na pasta dele.
              if (!Device.isAndroid)
                SettingRow(
                  icon: Icons.folder_rounded,
                  title: 'Pasta do cache',
                  subtitle: storage?.cachePath,
                  onTap: () => _editFolder(context),
                ),
            ],
          ),
          SettingGroup(
            title: 'Apagar dados',
            note: 'Tudo isto fica só neste aparelho.',
            children: [
              for (final d in page._dataItems)
                SettingRow(icon: d.icon, title: d.title, subtitle: d.subtitle, onTap: () => page._clear(d)),
            ],
          ),
          SettingGroup(
            title: 'Sobre o Voltz',
            children: [
              SettingRow(
                icon: Icons.system_update_rounded,
                title: 'Procurar atualização',
                value: core.appVersion(),
                busy: page._checkingUpdate,
                onTap: page._checkUpdate,
              ),
              if (!Device.isAndroid)
                ValueListenableBuilder(
                  valueListenable: maxFluidity,
                  builder: (context, on, _) => SettingRow.toggle(
                    icon: Icons.speed_rounded,
                    title: 'Fluidez máxima',
                    subtitle: 'Acima de 100 Hz, usa mais a placa de vídeo',
                    on: on,
                    onChanged: setMaxFluidity,
                  ),
                ),
              ValueListenableBuilder(
                valueListenable: showFrameMeter,
                builder: (context, on, _) => SettingRow.toggle(
                  icon: Icons.monitor_heart_rounded,
                  title: 'Medidor de desempenho',
                  subtitle: 'Mostra o tempo de cada quadro até fechar o app',
                  on: on,
                  onChanged: (v) => showFrameMeter.value = v,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _pickSpeed(BuildContext context, String title, TextEditingController field) async {
    final now = page._int(field);
    const choices = [0, 256, 512, 1024, 2048, 5120, 10240];
    final picked = await showOptions<int>(
      context,
      title: title,
      options: [
        for (final v in choices) AppOption(v, _speed(v), selected: v == now),
        AppOption(
          -1,
          choices.contains(now) ? 'Outro valor…' : 'Outro valor (${_speed(now)})',
          selected: !choices.contains(now),
        ),
      ],
    );
    if (picked == null) return;
    if (picked >= 0) return page._change(() => field.text = '$picked');
    if (!context.mounted) return;
    final typed = await _askText(
      context,
      title: title,
      label: 'KB por segundo',
      initial: '$now',
      number: true,
    );
    if (typed != null) page._change(() => field.text = '${int.tryParse(typed) ?? 0}');
  }

  Future<void> _pickPeers(BuildContext context) async {
    var peers = page._peers;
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
    if (picked != null) page._change(() => page._peers = picked);
  }

  Future<void> _editPort(BuildContext context) async {
    final typed = await _askText(
      context,
      title: 'Porta BitTorrent',
      label: 'Porta (0 = aleatória)',
      help: 'Fixe uma só se você abriu essa porta no roteador.',
      initial: page._port.text,
      number: true,
    );
    if (typed != null) page._change(() => page._port.text = '${int.tryParse(typed) ?? 0}');
  }

  Future<void> _editFolder(BuildContext context) async {
    final typed = await _askText(
      context,
      title: 'Pasta do cache',
      label: r'Vazio = pasta do app. Ex.: D:\Videos',
      help: 'O app usa uma subpasta própria e só apaga o que está nela.',
      initial: page._cacheDir.text,
    );
    if (typed != null) page._change(() => page._cacheDir.text = typed);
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
    page._restoreDefaults();
    await page._autoSave();
  }
}

/// Pede um texto ou número num painel. `null` se a pessoa desistiu.
Future<String?> _askText(
  BuildContext context, {
  required String title,
  required String label,
  String? help,
  required String initial,
  bool number = false,
}) {
  var text = initial;
  return showPanel<String>(
    context: context,
    builder: (context) => AppPanel(
      title: Text(title),
      content: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: TextFormField(
          initialValue: initial,
          autofocus: true,
          keyboardType: number ? TextInputType.number : TextInputType.text,
          inputFormatters: [if (number) FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: label, helperText: help, helperMaxLines: 2),
          onChanged: (v) => text = v,
          onFieldSubmitted: (v) => Navigator.pop(context, v.trim()),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, text.trim()), child: const Text('Salvar')),
      ],
    ),
  );
}
