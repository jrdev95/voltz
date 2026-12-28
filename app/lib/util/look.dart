import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../src/rust/api/app.dart' as core;
import 'device.dart';

/// O visual do app no celular e no tablet, escolhido em Ajustes.
enum AppLook {
  voltz('voltz', 'Voltz'),
  material('material', 'Material 3 Expressive'),
  hyper('hyperos', 'HyperOS 4'),
  nothing('nothing', 'Nothing OS');

  const AppLook(this.id, this.label);

  /// Como fica guardado.
  final String id;
  final String label;

  static AppLook parse(String text) =>
      values.firstWhere((l) => l.id == text.trim(), orElse: () => AppLook.voltz);

  /// As cores do app acompanham a capa que está na tela.
  bool get followsCover => this == material || this == hyper;

  /// Letra do app inteiro (`null` = a do aparelho).
  String? get font => switch (this) {
    hyper => 'Figtree',
    nothing => 'Geist',
    _ => null,
  };
}

/// TV e computador ficam sempre no visual do Voltz.
final appLook = ValueNotifier(AppLook.voltz);

File get _file => File('${core.dataDir()}${Platform.pathSeparator}tema.txt');

/// Lê a escolha guardada (depois do core abrir).
void loadLook() {
  if (!Device.isPhone) return;
  try {
    appLook.value = AppLook.parse(_file.readAsStringSync());
  } on FileSystemException {
    // Primeira vez: o visual do Voltz.
  }
}

void setLook(AppLook look) {
  appLook.value = look;
  _file.writeAsString(look.id).ignore();
  // Partes `const` e letras de botões não acompanham o tema sozinhas.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    void redraw(Element e) {
      e.markNeedsBuild();
      e.visitChildren(redraw);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(redraw);
  });
  WidgetsBinding.instance.scheduleFrame();
}

/// As cores e medidas que o tema do Flutter não tem. Vem junto com ele:
/// `Look.of(context)`.
@immutable
class Look extends ThemeExtension<Look> {
  const Look({
    required this.kind,
    required this.background,
    required this.sheet,
    required this.bar,
    required this.field,
    required this.card,
    required this.accent,
    required this.play,
    required this.onPlay,
    required this.muted,
    this.cover = 14,
    this.cardRadius = 20,
  });

  static const voltz = Look(
    kind: AppLook.voltz,
    background: Color(0xFF141414),
    sheet: Color(0xFF1E1E1E),
    bar: Color(0xFF1A1A1A),
    field: Color(0xD92C2C2C),
    card: Color(0x0DFFFFFF),
    accent: Color(0xFFFFDB6B),
    play: Colors.white,
    onPlay: Color(0xFF141414),
    muted: Color(0xFFC6C6C6),
  );

  static Look of(BuildContext context) => Theme.of(context).extension<Look>() ?? voltz;

  final AppLook kind;

  /// Fundo das telas. No HyperOS é o que aparece antes de a capa chegar.
  final Color background;

  /// Painéis que sobem de baixo.
  final Color sheet;

  /// Menu e barra de tempo.
  final Color bar;
  final Color field;
  final Color card;

  /// Progresso e escolhas.
  final Color accent;

  /// O botão de assistir.
  final Color play;
  final Color onPlay;
  final Color muted;

  /// Cantos das capas e dos cartões.
  final double cover;
  final double cardRadius;

  /// Texto que se toca. O vermelho do Nothing é escuro demais para letra pequena.
  Color get link => kind == AppLook.nothing ? Colors.white : accent;

  bool get isVoltz => kind == AppLook.voltz;

  /// Letra dos títulos grandes.
  TextStyle display(double size) => switch (kind) {
    AppLook.material => TextStyle(
      fontFamily: 'RobotoFlexWide',
      fontSize: size,
      fontWeight: FontWeight.w900,
      letterSpacing: size * -0.02,
      height: 1.1,
    ),
    AppLook.nothing => TextStyle(
      fontFamily: 'Doto',
      fontSize: size,
      fontWeight: FontWeight.w900,
      letterSpacing: size * -0.03,
      height: 1.1,
    ),
    _ => TextStyle(fontSize: size, fontWeight: FontWeight.w800, letterSpacing: -0.5, height: 1.1),
  };

  @override
  Look copyWith() => this;

  @override
  Look lerp(Look? other, double t) {
    if (other == null || t <= 0) return this;
    if (t >= 1 || other.kind != kind) return other;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return Look(
      kind: kind,
      background: mix(background, other.background),
      sheet: mix(sheet, other.sheet),
      bar: mix(bar, other.bar),
      field: mix(field, other.field),
      card: mix(card, other.card),
      accent: mix(accent, other.accent),
      play: mix(play, other.play),
      onPlay: mix(onPlay, other.onPlay),
      muted: mix(muted, other.muted),
      cover: other.cover,
      cardRadius: other.cardRadius,
    );
  }
}
