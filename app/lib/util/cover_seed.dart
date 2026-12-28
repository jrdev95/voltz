import 'dart:typed_data';

/// A cor que manda numa capa, como 0xFFRRGGBB, a partir dos pontos dela em RGBA.
/// `null` se a capa é praticamente em preto e branco.
int? seedFromPixels(Uint8List rgba) {
  const bins = 24; // fatias do círculo de cores
  final weight = List.filled(bins, 0.0);
  final sum = List.generate(bins, (_) => [0.0, 0.0, 0.0]);
  var total = 0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) continue;
    total++;
    final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
    final high = r > g ? (r > b ? r : b) : (g > b ? g : b);
    final low = r < g ? (r < b ? r : b) : (g < b ? g : b);
    final range = high - low;
    // Quase preto ou quase cinza não diz cor nenhuma.
    if (high < 40 || range < 24) continue;
    final hue = high == r
        ? ((g - b) / range) % 6
        : high == g
        ? (b - r) / range + 2
        : (r - g) / range + 4;
    final bin = (hue / 6 * bins).floor() % bins;
    final w = range / high * (high / 255);
    weight[bin] += w;
    sum[bin][0] += r * w;
    sum[bin][1] += g * w;
    sum[bin][2] += b * w;
  }
  var best = 0;
  for (var i = 1; i < bins; i++) {
    if (weight[i] > weight[best]) best = i;
  }
  final w = weight[best];
  if (total == 0 || w < total * 0.01) return null;
  int channel(int c) => (sum[best][c] / w).round().clamp(0, 255);
  return 0xFF000000 | channel(0) << 16 | channel(1) << 8 | channel(2);
}
