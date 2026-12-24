import 'package:flutter_test/flutter_test.dart';
import 'package:app/util/app_error.dart';

void main() {
  test('o erro que apareceu na TV: DNS, sem link nem rastro', () {
    final e = AppError.from(
      'AnyhowException(falha de rede: error sending request for url '
      '(https://torrentio.strem.fun/providers=yts|chave=SEGREDO/manifest.json): client error (Connect): '
      'dns error: error resolving DNS: failed to lookup address information: '
      'No address associated with hostname\n\nStack backtrace:\n   0: <unknown>\n   1: __start_thread)',
    );
    expect(e.code, 101);
    expect(e.detail.contains('SEGREDO'), isFalse);
    expect(e.detail.contains('backtrace'), isFalse);
    expect(e.detail.contains('torrentio.strem.fun'), isTrue);
  });

  test('mensagens do core', () {
    int code(String s) => AppError.from('AnyhowException($s)').code;
    expect(code('sem conexão com a internet'), 100);
    expect(code('conta: o código venceu'), 911);
    expect(code('conta: o acesso ao Google foi encerrado'), 913);
    expect(code('conta: o Google Drive respondeu HTTP 403 (accessNotConfigured)'), 916);
    expect(code('DNS não encontrou x.com'), 101);
    expect(code('x.com só resolve para endereços internos (bloqueado)'), 102);
    expect(code('o addon demorou demais para responder'), 103);
    expect(code('falha de rede: tcp connect error'), 105);
    expect(code('a URL do addon deve terminar em /manifest.json'), 201);
    expect(code('URL inválida: relative URL without a base'), 202);
    expect(code('http sem TLS só é aceito para endereços locais liberados'), 203);
    expect(code('endereço interno bloqueado: 10.0.0.1 (libere "addons locais" se for intencional)'), 204);
    expect(code('resposta inválida: expected value at line 1 column 1'), 301);
    expect(code('o addon respondeu HTTP 404'), 404);
    expect(code('o addon respondeu HTTP 503'), 503);
    expect(code('falha ao obter os metadados do torrent'), 702);
    expect(code('No space left on device (os error 28)'), 701);
    expect(code('qualquer coisa'), 999);
  });

  test('frase curta com o número', () {
    expect(
      AppError.from('AnyhowException(DNS não encontrou x.com)').line,
      'Este aparelho não encontrou o endereço x.com. (erro 101)',
    );
    expect(
      AppError.from('AnyhowException(porta: use 0 (aleatória) ou de 1024 a 65535)').message,
      'Porta: use 0 (aleatória) ou de 1024 a 65535',
    );
  });
}
