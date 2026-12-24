import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart' show SubtitleViewConfiguration;

import '../src/rust/api/app.dart' as app;

/// Fundo atrás do texto da legenda.
enum SubtitleBackground { none, black }

/// Cor do texto da legenda.
enum SubtitleColor { white, yellow }

/// Como o vídeo ocupa a tela.
enum VideoAspect {
  /// Imagem inteira, com faixas pretas se o formato não bater com a tela.
  original,

  /// Preenche a tela sem distorcer: corta um pouco das bordas.
  fill,

  /// Estica para a tela toda (pode distorcer).
  stretch,
}

/// Preferências do player, guardadas em `player.json` na pasta de dados do app
/// e reaproveitadas em todos os vídeos.
class VideoPrefs {
  const VideoPrefs({
    this.background = SubtitleBackground.black,
    this.color = SubtitleColor.white,
    this.fontSize = 36,
    this.aspect = VideoAspect.original,
    this.preferPtAudio = true,
    this.skipIntros = true,
  });

  final SubtitleBackground background;
  final SubtitleColor color;
  final double fontSize;
  final VideoAspect aspect;

  /// Põe no topo os streams dublados / com áudio em português e faz o player
  /// escolher a faixa de áudio em português sozinho.
  final bool preferPtAudio;

  /// Botões de pular abertura e resumo (busca os tempos em bases abertas).
  final bool skipIntros;

  static const fontSizes = <double>[28, 36, 44, 56];
  static const fontSizeLabels = ['Pequena', 'Média', 'Grande', 'Muito grande'];

  VideoPrefs copyWith({
    SubtitleBackground? background,
    SubtitleColor? color,
    double? fontSize,
    VideoAspect? aspect,
    bool? preferPtAudio,
    bool? skipIntros,
  }) {
    return VideoPrefs(
      background: background ?? this.background,
      color: color ?? this.color,
      fontSize: fontSize ?? this.fontSize,
      aspect: aspect ?? this.aspect,
      preferPtAudio: preferPtAudio ?? this.preferPtAudio,
      skipIntros: skipIntros ?? this.skipIntros,
    );
  }

  BoxFit get fit => switch (aspect) {
    VideoAspect.original => BoxFit.contain,
    VideoAspect.fill => BoxFit.cover,
    VideoAspect.stretch => BoxFit.fill,
  };

  /// Estilo usado pelo media_kit para desenhar a legenda.
  SubtitleViewConfiguration get subtitles {
    final textColor = color == SubtitleColor.yellow ? const Color(0xFFFFE14D) : Colors.white;
    final noBackground = background == SubtitleBackground.none;
    return SubtitleViewConfiguration(
      style: TextStyle(
        height: 1.35,
        fontSize: fontSize,
        color: textColor,
        fontWeight: noBackground ? FontWeight.w600 : FontWeight.normal,
        backgroundColor: noBackground ? Colors.transparent : const Color(0xCC000000),
        // Sem fundo, um contorno escuro deixa o texto legível em cenas claras.
        shadows: noBackground
            ? const [
                Shadow(color: Colors.black, blurRadius: 3),
                Shadow(color: Colors.black, offset: Offset(1.5, 1.5), blurRadius: 2),
                Shadow(color: Colors.black, offset: Offset(-1.5, -1.5), blurRadius: 2),
              ]
            : null,
      ),
      textAlign: TextAlign.center,
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
    );
  }

  Map<String, Object> toJson() => {
    'background': background.name,
    'color': color.name,
    'fontSize': fontSize,
    'aspect': aspect.name,
    'preferPtAudio': preferPtAudio,
    'skipIntros': skipIntros,
  };

  static VideoPrefs fromJson(Map<String, dynamic> json) {
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.where((v) => v.name == name).firstOrNull ?? fallback;
    const d = VideoPrefs();
    final size = json['fontSize'];
    return VideoPrefs(
      background: pick(SubtitleBackground.values, json['background'], d.background),
      color: pick(SubtitleColor.values, json['color'], d.color),
      fontSize: size is num && fontSizes.contains(size.toDouble()) ? size.toDouble() : d.fontSize,
      // Aspecto não passa de um vídeo para outro: todo vídeo abre em Original
      // (Preencher/Esticar valem só para o vídeo em que foram escolhidos).
      aspect: VideoAspect.original,
      preferPtAudio: json['preferPtAudio'] is bool ? json['preferPtAudio'] as bool : d.preferPtAudio,
      skipIntros: json['skipIntros'] is bool ? json['skipIntros'] as bool : d.skipIntros,
    );
  }

  static File get _file => File('${app.dataDir()}${Platform.pathSeparator}player.json');

  /// Lê as preferências; arquivo ausente ou corrompido volta ao padrão.
  static VideoPrefs load() {
    try {
      final f = _file;
      if (!f.existsSync()) return const VideoPrefs();
      final json = jsonDecode(f.readAsStringSync());
      return json is Map<String, dynamic> ? fromJson(json) : const VideoPrefs();
    } catch (_) {
      return const VideoPrefs();
    }
  }

  /// Avisado a cada mudança guardada (a conta leva para os outros aparelhos).
  static VoidCallback? onSaved;

  Future<void> save() async {
    try {
      final f = _file;
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(toJson()));
      await tmp.rename(f.path);
      onSaved?.call();
    } catch (_) {
      // Preferência de exibição: se não gravar, vale só para esta sessão.
    }
  }
}
