/// Traduz qualquer falha do app para algo que dá para ler: uma frase, uma dica
/// e um número. O texto original vira só o detalhe técnico, sem o rastro
/// interno e sem o caminho dos links (que pode ter chaves pessoais).
///
/// Números: 1xx rede · 2xx link do addon · 3xx resposta do addon ·
/// 4xx/5xx o próprio código HTTP do servidor · 7xx vídeo e armazenamento ·
/// 8xx valor recusado · 90x atualização · 91x conta · 999 não identificado. Lista em installer/ERROS.md.
class AppError {
  const AppError(this.code, this.message, {this.hint, this.detail = ''});

  final int code;
  final String message;
  final String? hint;
  final String detail;

  /// Uma linha, para avisos rápidos e listas.
  String get line => '$message (erro $code)';

  factory AppError.from(Object error) {
    final raw = _clean(error.toString());
    final low = raw.toLowerCase();
    bool has(List<String> parts) => parts.any(low.contains);
    AppError e(int code, String message, [String? hint]) => AppError(code, message, hint: hint, detail: raw);

    if (has(['conta:'])) {
      if (has(['código venceu'])) {
        return e(911, 'O código venceu.', 'Tente de novo e digite o código novo no Google.');
      }
      if (has(['acesso foi recusado'])) {
        return e(912, 'O acesso não foi liberado no Google.', 'Se foi sem querer, tente de novo.');
      }
      if (has(['faltou liberar'])) {
        return e(912, 'Faltou liberar o Google Drive.', 'Tente de novo e deixe essa permissão marcada.');
      }
      if (has(['foi encerrado'])) {
        return e(
          913,
          'A conta foi desconectada.',
          'Entre com o Google de novo. Nada foi apagado deste aparelho.',
        );
      }
      if (has(['versão mais nova'])) {
        return e(914, 'Outro aparelho usa uma versão mais nova do app.', 'Atualize este para sincronizar.');
      }
      if (has(['outro aparelho está'])) {
        return e(915, 'Outro aparelho está sincronizando.', 'O app tenta de novo sozinho.');
      }
      return e(916, 'O Google não aceitou o pedido.', 'Tente de novo mais tarde.');
    }
    if (has(['sem conexão com a internet'])) {
      return e(100, 'Sem conexão com a internet.', 'Confira o Wi-Fi ou o cabo deste aparelho.');
    }
    final dns = RegExp(r'DNS não encontrou (\S+)').firstMatch(raw);
    if (dns != null || has(['dns error', 'failed to lookup address', 'no address associated'])) {
      final host = dns?.group(1);
      return e(
        101,
        'Este aparelho não encontrou o endereço ${host == null || host.isEmpty ? 'do servidor' : host}.',
        'O app também procurou no Cloudflare e no Google, fora do DNS da rede. '
            'Confira se o endereço está certo; o site pode ter saído do ar, ou a rede bloqueia essa consulta.',
      );
    }
    if (has(['só resolve para endereços internos'])) {
      return e(
        102,
        'A rede desviou este endereço.',
        'O DNS respondeu com um endereço interno, comum em bloqueios, e o app não '
            'conseguiu consultar o Cloudflare nem o Google. Tente em outra rede.',
      );
    }
    if (has(['deve terminar em /manifest.json'])) {
      return e(201, 'Este link não é de um addon.', 'O link precisa terminar em /manifest.json.');
    }
    if (has(['url inválida', 'url sem host'])) {
      return e(202, 'O link está incompleto ou errado.', 'Copie de novo na página do addon.');
    }
    if (has(['protocolo não permitido', 'http sem tls', 'usuário/senha embutidos'])) {
      return e(203, 'O link não é seguro.', 'Use um link que comece com https://.');
    }
    if (has(['endereço interno bloqueado'])) {
      return e(204, 'O link aponta para dentro da sua rede.', 'O app só aceita addons da internet.');
    }
    if (has(['demorou demais', 'timed out', 'timeout', 'tempo esgotado'])) {
      return e(103, 'O servidor demorou demais para responder.', 'Tente de novo em alguns instantes.');
    }
    if (has(['certificate', 'certificado', 'tls', 'handshake'])) {
      return e(104, 'A conexão segura falhou.', 'Confira se a data e a hora do aparelho estão certas.');
    }

    if (has(['resposta inválida'])) {
      return e(301, 'O servidor não respondeu como um addon.', 'Confira o link ou tente mais tarde.');
    }
    if (has(['resposta maior que o limite'])) {
      return e(302, 'A resposta do addon é grande demais.');
    }
    if (has(['não oferece este recurso', 'exige o argumento'])) {
      return e(303, 'O addon não oferece este conteúdo.');
    }
    if (has(['nenhuma fonte para'])) {
      return e(
        305,
        'Nenhum addon tem uma fonte para este episódio.',
        'Abra a página da série e tente mais tarde.',
      );
    }
    if (has(['não está mais instalado'])) {
      return e(304, 'Este addon não está mais instalado.');
    }
    final http = RegExp(r'HTTP (\d{3})').firstMatch(raw);
    if (http != null) {
      final status = int.parse(http.group(1)!);
      return switch (status) {
        404 => e(status, 'O servidor não encontrou este conteúdo.', 'Confira se o link está completo.'),
        401 || 403 => e(
          status,
          'O servidor recusou o acesso.',
          'O link pode ter vencido: gere outro no site do addon.',
        ),
        429 => e(status, 'O servidor recebeu pedidos demais.', 'Espere alguns minutos.'),
        >= 500 => e(status, 'O servidor está com problemas.', 'Não é no seu aparelho. Tente mais tarde.'),
        _ => e(status, 'O servidor recusou o pedido.'),
      };
    }

    if (has(['no space left', 'os error 28', 'os error 112', 'not enough space'])) {
      return e(701, 'Não há espaço livre no aparelho.', 'Libere espaço ou escolha um arquivo menor.');
    }
    if (has(['metadados do torrent', 'nenhum par respondeu'])) {
      return e(702, 'Nenhum par respondeu para este vídeo.', 'Escolha outra opção da lista, com mais seeds.');
    }
    if (has(['sem arquivos', 'não tem vídeo', 'fileidx'])) {
      return e(703, 'Este torrent não tem um vídeo que dê para tocar.', 'Escolha outra opção da lista.');
    }
    if (has(['sessão bittorrent', 'sockets ipv6'])) {
      return e(704, 'O motor de vídeo não iniciou.', 'Feche o app por completo e abra de novo.');
    }
    if (has(['falha ao adicionar o torrent', 'torrent não foi iniciado'])) {
      return e(705, 'Não deu para abrir este torrent.', 'Escolha outra opção da lista.');
    }
    if (has(['reprodução encerrada'])) {
      return e(707, 'O vídeo foi encerrado antes da hora.', 'Volte e abra de novo.');
    }
    if (has(['permission denied', 'acesso negado', 'sem permissão', 'os error 5)', 'os error 13'])) {
      return e(706, 'O app não tem permissão para gravar.');
    }

    if (has(['assinatura diferente'])) {
      return e(
        901,
        'Esta versão foi assinada com outra chave.',
        'Desinstale o VoltzCine deste aparelho e instale a versão nova.',
      );
    }
    if (has(['chegou corrompido', 'update.json', 'desviada para um endereço'])) {
      return e(
        902,
        'O arquivo da atualização não passou na conferência.',
        'Nada foi instalado. Tente de novo.',
      );
    }
    if (has(['instalação recusada', 'não abriu a tela de instalação'])) {
      return e(
        903,
        'O aparelho não deixou instalar.',
        'Permita instalar apps pelo VoltzCine nas configurações do aparelho.',
      );
    }

    // Valores recusados: o core já explica em português.
    if (has(['pares por vídeo:', 'porta: use', 'pasta do cache', 'opção inválida', 'endereço inválido'])) {
      return e(801, '${raw[0].toUpperCase()}${raw.substring(1)}');
    }
    if (has([
      'falha de rede',
      'connect',
      'connection',
      'network',
      'socketexception',
      'error sending request',
    ])) {
      return e(105, 'Não deu para falar com o servidor.', 'Confira a internet ou tente mais tarde.');
    }
    return e(999, 'Algo não funcionou.', 'Tente de novo. Se continuar, anote o número do erro.');
  }

  /// Tira o invólucro da exceção, o rastro interno e o caminho dos links.
  static String _clean(String text) {
    var t = text.split(RegExp(r'\n\s*Stack backtrace:')).first.trim();
    final wrap = RegExp(r'^(?:\w*Exception|\w*Error)\s*[(:]\s*').firstMatch(t);
    if (wrap != null) {
      t = t.substring(wrap.end);
      if (wrap.group(0)!.contains('(') && t.endsWith(')') && !_balanced(t)) t = t.substring(0, t.length - 1);
    }
    t = t.replaceAllMapped(RegExp(r'(\w+://[^/\s)?]+)[/?][^\s)]*'), (m) => '${m[1]}/…');
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length > 400 ? '${t.substring(0, 400)}…' : t;
  }

  static bool _balanced(String t) => '('.allMatches(t).length == ')'.allMatches(t).length;
}
