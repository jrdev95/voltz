part of 'settings_page.dart';

/// Ajustes no celular em pé: linhas curtas com o valor à vista. Cada escolha
/// abre um painel embaixo e é salva na hora, sem botão "Salvar".
class _MobileSettings extends StatelessWidget {
  const _MobileSettings(this.page);

  final _SettingsPageState page;

  static Future<void> _pickLook(BuildContext context) async {
    final now = appLook.value;
    final picked = await showOptions<AppLook>(
      context,
      title: 'Visual',
      options: [for (final l in AppLook.values) AppOption(l, l.label, selected: l == now)],
    );
    if (picked != null && picked != now) setLook(picked);
  }

  @override
  Widget build(BuildContext context) {
    final storage = page._storage;
    return Scaffold(
      body: PageBody(
        children: [
          const PageHeader(title: 'Ajustes', subtitle: 'As mudanças são salvas na hora'),
          if (page._needsRestart)
            Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Material(
                color: Colors.white.withValues(alpha: 0.1),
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
          if (page._account.available)
            SettingGroup(
              title: 'Conta',
              note: page._account.signedIn
                  ? 'Este aparelho acompanha os outros com a mesma conta do Google.'
                  : 'Fica num arquivo do VoltzCine no seu Google Drive.',
              children: page._account.signedIn
                  ? [
                      SettingRow(
                        icon: Icons.sync_rounded,
                        title: 'Sincronizar agora',
                        subtitle: page._syncStatus,
                        busy: page._account.syncing,
                        onTap: page._account.sync,
                      ),
                      SettingRow(
                        icon: Icons.logout_rounded,
                        title: 'Sair deste aparelho',
                        onTap: page._signOut,
                      ),
                    ]
                  : [
                      SettingRow(
                        icon: Icons.account_circle_outlined,
                        title: 'Entrar com o Google',
                        subtitle: _SettingsPageState._accountAbout,
                        onTap: page._signIn,
                      ),
                    ],
            ),
          SettingGroup(
            title: 'Aparência',
            note: appLook.value.followsCover ? 'As cores acompanham a capa que está na tela.' : null,
            children: [
              SettingRow(
                icon: Icons.palette_outlined,
                title: 'Visual',
                value: Look.of(context).kind.label,
                onTap: () => _pickLook(context),
              ),
            ],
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
              SettingRow.toggle(
                icon: Icons.fast_forward_rounded,
                title: 'Pular abertura e resumo',
                subtitle: _SettingsPageState._skipAbout,
                on: page._skipIntros,
                onChanged: page._setSkipIntros,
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
                onTap: () => page._pickSpeed(context, 'Limite de download', page._download),
              ),
              SettingRow(
                icon: Icons.upload_rounded,
                title: 'Limite de envio',
                value: _speed(page._saved.uploadLimitKib),
                onTap: () => page._pickSpeed(context, 'Limite de envio', page._upload),
              ),
              SettingRow(
                icon: Icons.groups_rounded,
                title: 'Pares por vídeo',
                value: '${page._peers.round()}',
                onTap: () => page._pickPeers(context),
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
                onTap: () => page._editPort(context),
              ),
              SettingRow(
                icon: Icons.settings_backup_restore_rounded,
                title: 'Restaurar padrão',
                onTap: () => page._confirmRestore(context),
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
                  onTap: () => page._editFolder(context),
                ),
            ],
          ),
          SettingGroup(
            title: 'Apagar dados',
            note: page._dataAbout('neste aparelho'),
            children: [
              for (final d in page._dataItems)
                SettingRow(icon: d.icon, title: d.title, subtitle: d.subtitle, onTap: () => page._clear(d)),
            ],
          ),
          SettingGroup(
            title: 'Sobre o VoltzCine',
            children: [
              SettingRow(
                icon: Icons.system_update_rounded,
                title: 'Procurar agora',
                subtitle: 'Você está na versão ${core.appVersion()}',
                busy: page._checkingUpdate,
                onTap: page._checkUpdate,
              ),
              ValueListenableBuilder(
                valueListenable: updateMode,
                builder: (context, mode, _) => SettingRow(
                  icon: Icons.update_rounded,
                  title: 'Procurar atualizações',
                  value: mode.label,
                  onTap: () => pickUpdateMode(context),
                ),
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
}
