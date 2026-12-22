import 'package:app/util/app_error.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('falhas da atualização têm número próprio', () {
    int code(String s) => AppError.from(s).code;
    expect(code('assinatura diferente da instalada'), 901);
    expect(code('AnyhowException(o arquivo da atualização chegou corrompido)'), 902);
    expect(code('instalação recusada: INSTALL_FAILED_USER_RESTRICTED'), 903);
    expect(code('no space left'), 701);
    expect(code('AnyhowException(o GitHub respondeu HTTP 503)'), 503);
  });
}
