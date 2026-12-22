import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../util/device.dart';

/// Na TV, o decodificador do aparelho entrega cada quadro direto na tela. O
/// caminho normal copia o quadro pela memória para aplicar efeitos, e o
/// processador de uma TV não dá conta (2 a 3 quadros por segundo).
VideoControllerConfiguration videoOutput() => Device.isTv
    ? const VideoControllerConfiguration(vo: 'mediacodec_embed', hwdec: 'mediacodec')
    : const VideoControllerConfiguration();

/// Quem está decodificando o vídeo, para o painel de números do player.
class DecoderInfo {
  const DecoderInfo(this.label, {required this.hardware});

  /// "HEVC 3840×2160 · decodificador da TV".
  final String label;
  final bool hardware;
}

/// Confere se o decodificador da TV assumiu o vídeo. Sem ele, a saída direta
/// não mostra imagem nenhuma: volta para a saída comum, mais lenta, que
/// aceita qualquer formato.
Future<DecoderInfo?> checkTvDecoder(Player player) async {
  final mpv = player.platform;
  if (!Device.isTv || mpv is! NativePlayer) return null;
  final format = await mpv.getProperty('video-format');
  if (format.isEmpty) return null; // ainda abrindo, ou só áudio
  Future<bool> onHardware() async => (await mpv.getProperty('hwdec-current')).startsWith('mediacodec');
  var hardware = await onHardware();
  if (!hardware) {
    // Pode ser só o decodificador sendo refeito: confirma antes de trocar.
    await Future<void>.delayed(const Duration(seconds: 2));
    hardware = await onHardware();
  }
  if (!hardware && await mpv.getProperty('current-vo') == 'mediacodec_embed') {
    // Troca de qualidade por velocidade: aqui quem trabalha é o processador.
    await mpv.setProperty('profile', 'fast');
    await mpv.setProperty('vd-lavc-fast', 'yes');
    await mpv.setProperty('vd-lavc-skiploopfilter', 'nonref');
    await mpv.setProperty('hwdec', 'no');
    await mpv.setProperty('vo', 'gpu');
  }
  final w = player.state.width, h = player.state.height;
  final size = w == null || h == null ? '' : ' $w×$h';
  return DecoderInfo(
    '${format.toUpperCase()}$size · ${hardware ? 'decodificador da TV' : 'processador'}',
    hardware: hardware,
  );
}
