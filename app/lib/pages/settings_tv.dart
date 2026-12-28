part of 'settings_page.dart';

/// Ajustes na TV: seções à esquerda, que abrem só de passar por elas, e linhas
/// grandes à direita. OK muda ou abre as opções; tudo é salvo na hora.
class _TvSettings extends StatelessWidget {
  const _TvSettings(this.page);

  final _SettingsPageState page;

  List<(String, IconData)> get _sections => [
    if (page._account.available) ('Conta', Icons.account_circle_outlined),
    ('Reprodução', Icons.play_circle_outline_rounded),
    ('Rede', Icons.wifi_rounded),
    ('Trackers', Icons.hub_outlined),
    ('Armazenamento', Icons.sd_storage_outlined),
    ('Estatísticas', Icons.insights_rounded),
    ('Privacidade', Icons.lock_outline_rounded),
    ('Sobre', Icons.info_outline_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final open = page._open;
    final index = _sections.indexWhere((s) => s.$1 == open);
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 252,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(TvNav.inset - 16, 12, 0, 32),
              children: [
                TvMenu(
                  key: tvSections,
                  count: _sections.length,
                  selected: index < 0 ? 0 : index,
                  onFocused: (i) => page._openSection(_sections[i].$1),
                  builder: (context, i, node, onFocus) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: FocusTile(
                      focusNode: node,
                      onFocus: onFocus,
                      selected: i == index,
                      onTap: () => node.focusInDirection(TraversalDirection.right),
                      builder: (context, c) => Row(
                        spacing: 14,
                        children: [
                          Icon(_sections[i].$2, size: 22),
                          Expanded(
                            child: Text(
                              _sections[i].$1,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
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
      'Armazenamento' => ('O que é baixado de um vídeo é apagado quando você sai dele.', _storage()),
      'Privacidade' => (page._dataAbout('neste aparelho'), _privacy()),
      'Sobre' => ('Versão, atualizações e desempenho.', _about(context)),
      _ => ('Como o VoltzCine escolhe e começa os vídeos.', _playback()),
    };
    return PageBody(
      key: ValueKey(open),
      children: [
        PageHeader(title: open, subtitle: about),
        ...rows,
        const SizedBox(height: 16),
        ...page._notices(context),
      ],
    );
  }

  List<Widget> _account() => page._account.signedIn
      ? [
          TvRow(
            title: 'Sincronizar agora',
            about: page._syncStatus,
            onTap: page._account.syncing ? null : page._account.sync,
          ),
          TvRow(title: 'Sair deste aparelho', about: 'Os outros continuam conectados.', onTap: page._signOut),
        ]
      : [
          TvRow(
            title: 'Entrar com o Google',
            about: 'Fica num arquivo do VoltzCine no seu Google Drive.',
            value: 'Entrar',
            onTap: page._signIn,
          ),
        ];

  List<Widget> _playback() => [
    TvRow(
      title: 'Português primeiro',
      about: 'Fontes dubladas no topo e áudio em português ao começar.',
      on: page._preferPt,
      onTap: () => page._setPreferPt(!page._preferPt),
    ),
    TvRow(
      title: 'Verificar fontes',
      about: 'Consulta nos trackers os seeders reais de cada fonte.',
      on: page._probe,
      onTap: () => page._setProbe(!page._probe),
    ),
    TvRow(
      title: 'Pular abertura e resumo',
      about: '${_SettingsPageState._skipAbout}.',
      on: page._skipIntros,
      onTap: () => page._setSkipIntros(!page._skipIntros),
    ),
    if (page.widget.onReloadCatalogs != null)
      TvRow(
        title: 'Recarregar catálogos',
        about: 'Busca de novo as fileiras da tela inicial.',
        onTap: page.widget.onReloadCatalogs,
      ),
  ];

  List<Widget> _network(BuildContext context) => [
    TvRow(
      title: 'Limite de download',
      about: 'Deixe sem limite para o vídeo carregar mais rápido.',
      value: _speed(page._int(page._download)),
      onTap: () => page._pickSpeed(context, 'Limite de download', page._download),
    ),
    TvRow(
      title: 'Limite de envio',
      about: 'Limite só se a internet ficar lenta.',
      value: _speed(page._int(page._upload)),
      onTap: () => page._pickSpeed(context, 'Limite de envio', page._upload),
    ),
    TvRow(
      title: 'Pares por vídeo',
      about: 'Roteadores simples podem engasgar acima de 300.',
      value: '${page._peers.round()}',
      onTap: () => _pickPeers(context),
    ),
    TvRow(
      title: 'Conectar também por UDP',
      about: 'O uTP, preferido por muitos programas de torrent.',
      on: page._utp,
      onTap: () => page._change(() => page._utp = !page._utp),
    ),
    TvRow(
      title: 'Abrir porta no roteador',
      about: 'Mais pares conseguem se conectar a você.',
      on: page._upnp,
      onTap: () => page._change(() => page._upnp = !page._upnp),
    ),
    TvRow(
      title: 'Porta BitTorrent',
      value: page._int(page._port) == 0 ? 'Aleatória' : page._port.text,
      onTap: () => page._editPort(context),
    ),
    TvRow(title: 'Restaurar padrão', onTap: () => page._confirmRestore(context)),
  ];

  /// Uma barra de arrastar é ruim no controle: na TV, valores prontos.
  Future<void> _pickPeers(BuildContext context) async {
    final now = page._peers.round();
    final picked = await showOptions<int>(
      context,
      title: 'Pares por vídeo',
      options: [
        for (final v in const [50, 100, 150, 200, 300, 400, 500]) AppOption(v, '$v', selected: v == now),
      ],
    );
    if (picked != null) page._change(() => page._peers = picked.toDouble());
  }

  List<Widget> _storage() {
    final info = page._storage;
    return [
      TvRow(
        title: 'Ocupado agora',
        about: 'Um vídeo 4K pode ocupar vários GB enquanto você assiste.',
        value: info == null ? '…' : _bytes(info.cacheBytes.toInt()),
        onTap: page._loadStorage,
      ),
    ];
  }

  List<Widget> _privacy() => [
    for (final d in page._dataItems)
      TvRow(
        title: d.title.replaceAll('"', ''),
        about: d.subtitle,
        value: 'Apagar',
        onTap: () => page._clear(d),
      ),
  ];

  List<Widget> _about(BuildContext context) => [
    TvRow(
      title: 'VoltzCine ${core.appVersion()}',
      about: 'Procura agora se há uma versão mais nova.',
      value: page._checkingUpdate ? 'Procurando…' : 'Procurar',
      onTap: page._checkingUpdate ? null : page._checkUpdate,
    ),
    ValueListenableBuilder(
      valueListenable: updateMode,
      builder: (context, mode, _) => TvRow(
        title: 'Procurar atualizações',
        about: 'Avisa quando sair uma versão nova; você decide se instala.',
        value: mode.label,
        onTap: () => pickUpdateMode(context),
      ),
    ),
    ValueListenableBuilder(
      valueListenable: showFrameMeter,
      builder: (context, on, _) => TvRow(
        title: 'Medidor de desempenho',
        about: 'Mostra num canto o tempo de cada quadro, até fechar o app.',
        on: on,
        onTap: () => showFrameMeter.value = !on,
      ),
    ),
    if (page._lastCrash != null)
      TvRow(title: 'O app fechou sozinho', about: 'Motivo dado pelo Android: ${page._lastCrash}'),
  ];
}
