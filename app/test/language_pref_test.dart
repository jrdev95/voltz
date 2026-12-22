import 'package:app/player/language_pref.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('dublado, nacional e pt-br são português', () {
    expect(ptAudioOf('Dexter - Ressurreição S02E01 WEB-DL 1080p x264 DUBLADO'), PtAudio.yes);
    expect(ptAudioOf('Filme.2024.1080p.NACIONAL.WEB-DL'), PtAudio.yes);
    expect(ptAudioOf('Show S01E01 1080p PT-BR'), PtAudio.yes);
    expect(ptAudioOf('Audio: Português + Inglês'), PtAudio.yes);
  });

  test('dual com sinal de português conta; dual sozinho não', () {
    // Lançamento brasileiro (Torrentio mostra as bandeiras como texto).
    expect(
      ptAudioOf(
        'Blade Runner 2099 S01E01 2160p AMZN WEB-DL DDP5 1 Atmos DV HDR H 265 DUAL-BiOMA\n'
        '👤 3 💾 6.66 GB ⚙️ UIndex\nDual Audio / 🇬🇧 / 🇯🇵 / 🇮🇹 / 🇵🇹 / 🇪🇸',
      ),
      PtAudio.yes,
    );
    expect(ptAudioOf('Dexter S02E01 WEB-DL 1080p x264 DUAL 5.1 MULTI'), PtAudio.yes);
    // Anime inglês + japonês.
    expect(ptAudioOf('[Group] Anime - 01 [1080p] Dual Audio (ENG/JPN)'), PtAudio.no);
  });

  test('só a bandeira é talvez (pode ser legenda)', () {
    expect(ptAudioOf('Blade Runner 2099 S01E01 1080p WEB H264-CAKES\n🇬🇧 / 🇵🇹 / 🇪🇸'), PtAudio.maybe);
    expect(ptAudioOf('Movie 2160p 🇧🇷'), PtAudio.maybe);
  });

  test('sem nada de português', () {
    expect(ptAudioOf('Movie.2023.2160p.WEB-DL.DDP5.1.Atmos-FLUX'), PtAudio.no);
    // "dual" no meio de outra palavra não conta.
    expect(ptAudioOf('Individual.Tales.2022.1080p 🇧🇷'), PtAudio.maybe);
    expect(ptAudioOf('Republic.Report.2021'), PtAudio.no);
  });
}
