part of 'settings_page.dart';

/// Ajustes no computador: seções à esquerda e uma por vez à direita. Trackers
/// e Estatísticas moram aqui, em vez de ocupar o menu principal.
///
/// Uma regra vale para todas: nome e explicação à esquerda, controle à
/// direita. Cada mudança é salva na hora.
class _DesktopSettings extends StatelessWidget {
  const _DesktopSettings(this.page);

  final _SettingsPageState page;

  List<String> get _sections => [
    if (page._account.available) 'Conta',
    'Reprodução',
    'Rede',
    'Trackers',
    'Armazenamento',
    'Estatísticas',
    'Privacidade',
    'Sobre',
  ];

  @override
  Widget build(BuildContext context) {
    final open = page._open;
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 248,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(32, 28, 0, 32),
              children: [
                for (final title in _sections)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: ListTile(
                      dense: true,
                      minTileHeight: 40,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                      selected: title == open,
                      selectedColor: Colors.white,
                      selectedTileColor: Colors.white.withValues(alpha: 0.1),
                      textColor: Colors.white70,
                      title: Text(
                        title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: title == open ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                      onTap: () => page._openSection(title),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: switch (open) {
              'Trackers' => const TrackerStatusPage(),
              'Estatísticas' => const DashboardPage(),
              _ => _pane(context, open),
            },
          ),
        ],
      ),
    );
  }

  Widget _pane(BuildContext context, String open) {
    final (about, rows) = switch (open) {
      'Conta' => (_SettingsPageState._accountAbout, _account()),
      'Rede' => ('Os limites de velocidade valem na hora, até com vídeo tocando.', _network(context)),
      'Armazenamento' => ('O que é baixado de um vídeo é apagado quando você sai dele.', _storage(context)),
      'Privacidade' => (
        page._dataAbout(Device.isAndroid ? 'neste aparelho' : 'neste computador'),
        _privacy(),
      ),
      'Sobre' => ('Versão, atualizações e desempenho.', _about(context)),
      _ => ('Como o VoltzCine escolhe e começa os vídeos.', _playback()),
    };
    return PageBody(
      key: ValueKey(open),
      maxWidth: 800,
      children: [
        PageHeader(title: open, subtitle: about),
        ...rows,
        // Embaixo: um aviso que surge não empurra as linhas sob o mouse.
        const SizedBox(height: 24),
        ...page._notices(context),
      ],
    );
  }

  List<Widget> _account() => page._account.signedIn
      ? [
          DeskRow(
            title: 'Conta conectada',
            about: page._syncStatus,
            control: DeskValueButton(
              label: 'Sincronizar agora',
              onPressed: page._account.syncing ? null : page._account.sync,
            ),
          ),
          DeskRow(
            title: 'Sair',
            about: 'Só neste aparelho. Os outros continuam conectados.',
            control: DeskValueButton(label: 'Sair', onPressed: page._signOut),
          ),
        ]
      : [
          DeskRow(
            title: 'Entrar com o Google',
            about: 'Fica num arquivo do VoltzCine no seu Google Drive. O app não vê os seus outros arquivos.',
            control: DeskValueButton(label: 'Entrar', onPressed: page._signIn),
          ),
        ];

  List<Widget> _playback() => [
    DeskRow(
      title: 'Português primeiro',
      about: 'Fontes dubladas no topo e áudio em português ao começar.',
      control: Switch(value: page._preferPt, onChanged: page._setPreferPt),
    ),
    DeskRow(
      title: 'Verificar fontes',
      about: 'Consulta nos trackers os seeders reais de cada fonte antes de você escolher.',
      control: Switch(value: page._probe, onChanged: page._setProbe),
    ),
    DeskRow(
      title: 'Pular abertura e resumo',
      about: '${_SettingsPageState._skipAbout}.',
      control: Switch(value: page._skipIntros, onChanged: page._setSkipIntros),
    ),
    if (page.widget.onReloadCatalogs != null)
      DeskRow(
        title: 'Recarregar catálogos',
        about: 'Busca de novo as fileiras da tela inicial.',
        control: DeskValueButton(label: 'Recarregar', onPressed: page.widget.onReloadCatalogs),
      ),
  ];

  List<Widget> _network(BuildContext context) => [
    const DeskGroup('Velocidade'),
    DeskRow(
      title: 'Limite de download',
      about: 'Deixe sem limite para o vídeo carregar mais rápido.',
      control: _speedMenu(context, 'Limite de download', page._download),
    ),
    DeskRow(
      title: 'Limite de envio',
      about: 'Quem envia costuma receber mais rápido. Limite só se a internet ficar lenta.',
      control: _speedMenu(context, 'Limite de envio', page._upload),
    ),
    const DeskGroup('Conexões'),
    DeskRow(
      title: 'Pares por vídeo',
      about: 'Mais pares dão mais reserva. Roteadores simples podem engasgar acima de 300.',
      control: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 200,
            child: Slider(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              value: page._peers.clamp(20, 500),
              min: 20,
              max: 500,
              onChanged: (v) => page._previewPeers((v / 10).round() * 10),
              onChangeEnd: (_) => page._autoSave(),
            ),
          ),
          SizedBox(
            width: 40,
            child: Text(
              '${page._peers.round()}',
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    ),
    DeskRow(
      title: 'Conectar também por UDP',
      about: 'O uTP, preferido por muitos programas de torrent, como o qBittorrent.',
      control: Switch(value: page._utp, onChanged: (v) => page._change(() => page._utp = v)),
    ),
    DeskRow(
      title: 'Abrir porta no roteador',
      about: 'Mais pares conseguem se conectar a você. Usa UPnP.',
      control: Switch(value: page._upnp, onChanged: (v) => page._change(() => page._upnp = v)),
    ),
    DeskRow(
      title: 'Porta BitTorrent',
      about: 'Escolha uma só se você mesmo abriu essa porta no roteador.',
      control: DeskValueButton(
        label: page._int(page._port) == 0 ? 'Aleatória' : page._port.text,
        onPressed: () => page._editPort(context),
      ),
    ),
    const SizedBox(height: 24),
    Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton(
        onPressed: () => page._confirmRestore(context),
        child: const Text('Restaurar padrão'),
      ),
    ),
  ];

  Widget _speedMenu(BuildContext context, String title, TextEditingController field) {
    final now = page._int(field);
    return PopupMenuButton<int>(
      tooltip: '',
      position: PopupMenuPosition.under,
      initialValue: now,
      onSelected: (v) =>
          v < 0 ? page._typeSpeed(context, title, field) : page._change(() => field.text = '$v'),
      itemBuilder: (_) => [
        for (final v in _speedChoices) PopupMenuItem(value: v, height: 40, child: Text(_speed(v))),
        const PopupMenuItem(value: -1, height: 40, child: Text('Outro valor…')),
      ],
      child: DeskValueBox(label: _speed(now), icon: Icons.expand_more_rounded),
    );
  }

  List<Widget> _storage(BuildContext context) {
    final info = page._storage;
    return [
      // No Android o app só pode gravar na pasta dele.
      if (!Device.isAndroid)
        DeskRow(
          title: 'Pasta do cache',
          about: info?.cachePath ?? '',
          control: DeskValueButton(label: 'Mudar', onPressed: () => page._editFolder(context)),
        ),
      DeskRow(
        title: 'Ocupado agora',
        about: 'Um vídeo 4K pode ocupar vários GB enquanto você assiste.',
        control: Text(
          info == null ? '…' : _bytes(info.cacheBytes.toInt()),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      if (info != null && !Device.isAndroid)
        DeskRow(
          title: 'Dados do app',
          about: info.dataDir,
          control: DeskValueButton(label: 'Abrir pasta', onPressed: () => page._openFolder(info.dataDir)),
        ),
    ];
  }

  List<Widget> _privacy() => [
    for (final d in page._dataItems)
      DeskRow(
        title: d.title.replaceAll('"', ''),
        about: d.subtitle,
        control: DeskValueButton(label: 'Apagar', onPressed: () => page._clear(d)),
      ),
  ];

  List<Widget> _about(BuildContext context) => [
    if (Device.isPhone)
      DeskRow(
        title: 'Visual',
        about: 'Cores, letras e cantos do app.',
        control: PopupMenuButton<AppLook>(
          tooltip: '',
          position: PopupMenuPosition.under,
          initialValue: appLook.value,
          onSelected: setLook,
          itemBuilder: (_) => [
            for (final l in AppLook.values) PopupMenuItem(value: l, height: 40, child: Text(l.label)),
          ],
          child: DeskValueBox(label: Look.of(context).kind.label, icon: Icons.expand_more_rounded),
        ),
      ),
    DeskRow(
      title: 'VoltzCine ${core.appVersion()}',
      about: 'Procura agora se há uma versão mais nova.',
      control: DeskValueButton(
        label: page._checkingUpdate ? 'Procurando…' : 'Procurar',
        onPressed: page._checkingUpdate ? null : page._checkUpdate,
      ),
    ),
    ValueListenableBuilder(
      valueListenable: updateMode,
      builder: (context, mode, _) => DeskRow(
        title: 'Procurar atualizações',
        about: 'Avisa quando sair uma versão nova; você decide se instala.',
        control: PopupMenuButton<UpdateMode>(
          tooltip: '',
          position: PopupMenuPosition.under,
          initialValue: mode,
          onSelected: setUpdateMode,
          itemBuilder: (_) => [
            for (final m in UpdateMode.values) PopupMenuItem(value: m, height: 40, child: Text(m.label)),
          ],
          child: DeskValueBox(label: mode.label, icon: Icons.expand_more_rounded),
        ),
      ),
    ),
    if (!Device.isAndroid)
      ValueListenableBuilder(
        valueListenable: maxFluidity,
        builder: (context, on, _) => DeskRow(
          title: 'Fluidez máxima',
          about: 'Em monitores acima de 100 Hz, usa cerca do dobro da placa de vídeo ao rolar.',
          control: Switch(value: on, onChanged: setMaxFluidity),
        ),
      ),
    ValueListenableBuilder(
      valueListenable: showFrameMeter,
      builder: (context, on, _) => DeskRow(
        title: 'Medidor de desempenho',
        about: 'Mostra num canto o tempo de cada quadro, até fechar o app.',
        control: Switch(value: on, onChanged: (v) => showFrameMeter.value = v),
      ),
    ),
  ];
}
