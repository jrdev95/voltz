import 'dart:math' as math;

/// Em que tamanho abrir uma imagem que ocupa [pixels] na tela. Sobe em degraus
/// de 1,4x: redimensionar a janela, ou a capa crescer um pouco, não abre a
/// imagem de novo a cada quadro.
int decodeSize(double pixels) {
  if (pixels <= 128) return 128;
  // A folga evita subir um degrau por erro de arredondamento.
  final step = (math.log(pixels / 128) / math.ln2 * 2 - 1e-9).ceil();
  return (128 * math.pow(2, step / 2)).round();
}
