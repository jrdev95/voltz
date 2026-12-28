import 'package:material_ui/material_ui.dart';

import '../widgets/common.dart' show corner;
import 'device.dart';
import 'fonts.dart';
import 'look.dart';

/// Antes de a primeira capa chegar, ou com uma capa sem cor: o amarelo do símbolo.
const defaultSeed = Color(0xFFFFDB6B);

// Voltar a um destaque que já passou não refaz as contas.
final _made = <(AppLook, Color), ThemeData>{};

/// O tema de um visual. [seed] é a cor da capa, para os que a acompanham.
ThemeData appTheme(AppLook kind, [Color seed = defaultSeed]) {
  final key = (kind, kind.followsCover ? seed : defaultSeed);
  final ready = _made[key];
  if (ready != null) return ready;
  if (_made.length >= 16) _made.remove(_made.keys.first);
  return _made[key] = switch (kind) {
    AppLook.voltz => _build(Look.voltz, _neutral(Look.voltz)),
    AppLook.material => _material(seed),
    AppLook.hyper => _hyper(seed),
    AppLook.nothing => _build(_nothing, _neutral(_nothing)),
  };
}

const _nothing = Look(
  kind: AppLook.nothing,
  background: Colors.black,
  sheet: Color(0xFF161616),
  bar: Color(0xFF1D1D1D),
  field: Color(0xF01D1D1D),
  card: Color(0xFF161616),
  accent: Color(0xFFD71921),
  play: Color(0xFFD71921),
  onPlay: Colors.white,
  muted: Color(0xFFB0B0B0),
  cover: 20,
  cardRadius: 28,
);

/// Tons de cinza com o botão principal em branco.
ColorScheme _neutral(Look look) {
  final black = look.kind == AppLook.nothing;
  return ColorScheme.fromSeed(
    seedColor: const Color(0xFF808080),
    brightness: Brightness.dark,
    dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
  ).copyWith(
    primary: Colors.white,
    onPrimary: look.background,
    surface: look.background,
    surfaceContainerLow: black ? const Color(0xFF121212) : const Color(0xFF1C1C1C),
    surfaceContainer: black ? const Color(0xFF161616) : const Color(0xFF1E1E1E),
    surfaceContainerHigh: black ? const Color(0xFF1D1D1D) : const Color(0xFF262626),
  );
}

ThemeData _material(Color seed) {
  final s = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: Brightness.dark,
    dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
  );
  return _build(
    Look(
      kind: AppLook.material,
      background: s.surface,
      sheet: s.surfaceContainerHigh,
      bar: s.surfaceContainerHighest,
      field: s.surfaceContainerHigh,
      card: s.surfaceContainer,
      accent: s.primary,
      play: s.primary,
      onPlay: s.onPrimary,
      muted: s.onSurfaceVariant,
      cover: 20,
      cardRadius: 28,
    ),
    s,
  );
}

ThemeData _hyper(Color seed) {
  final hsl = HSLColor.fromColor(seed);
  // Escuro o bastante para o texto branco, com a cor da capa ainda aparecendo.
  Color tone(double light) =>
      hsl.withSaturation((hsl.saturation * 0.6).clamp(0.12, 0.45)).withLightness(light).toColor();
  final look = Look(
    kind: AppLook.hyper,
    background: tone(0.09),
    sheet: tone(0.14),
    bar: tone(0.12).withValues(alpha: 0.36),
    field: tone(0.12).withValues(alpha: 0.36),
    card: tone(0.10).withValues(alpha: 0.52),
    accent: defaultSeed,
    play: Colors.white,
    onPlay: tone(0.14),
    muted: const Color(0xDEFFFFFF),
    cover: 22,
    cardRadius: 28,
  );
  return _build(
    look,
    _neutral(look).copyWith(
      surfaceContainerLow: tone(0.12),
      surfaceContainer: tone(0.14),
      surfaceContainerHigh: tone(0.18),
      surfaceContainerHighest: tone(0.22),
      onSurfaceVariant: const Color(0xD1FFFFFF),
    ),
  );
}

ThemeData _build(Look look, ColorScheme scheme) {
  const transitions = ZoomPageTransitionsBuilder();
  final radius12 = BorderRadius.circular(corner(12));
  final radius16 = BorderRadius.circular(corner(16));
  final OutlinedBorder stadium = Device.isSoft
      ? const StadiumBorder()
      : RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
  final hairline = BorderSide(color: Colors.white.withValues(alpha: 0.07));
  return ThemeData(
    useMaterial3: true,
    fontFamily: look.kind.font,
    extensions: [look],
    colorScheme: scheme,
    scaffoldBackgroundColor: look.background,
    splashFactory: Device.isTv ? NoSplash.splashFactory : InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: look.background,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLow,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(corner(20)), side: hairline),
    ),
    chipTheme: ChipThemeData(
      shape: stadium,
      side: BorderSide.none,
      backgroundColor: Colors.white.withValues(alpha: 0.06),
      selectedColor: Colors.white.withValues(alpha: 0.22),
    ),
    // Campos: preenchidos, cantos arredondados, sem borda (só um contorno ao focar).
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.05),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      border: OutlineInputBorder(borderRadius: radius16, borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: radius16, borderSide: hairline),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius16,
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.5)),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: radius16,
        borderSide: BorderSide(color: scheme.error),
      ),
      helperStyle: TextStyle(color: Colors.white.withValues(alpha: 0.45)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: stadium,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        textStyle: appText(weight: FontWeight.w700, size: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: stadium,
        side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        textStyle: appText(weight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: stadium,
        textStyle: appText(weight: FontWeight.w600),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(shape: Device.isSoft ? const CircleBorder() : stadium),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: stadium,
        side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        selectedBackgroundColor: Colors.white.withValues(alpha: 0.16),
        selectedForegroundColor: Colors.white,
        textStyle: appText(weight: FontWeight.w600),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? scheme.onPrimary : Colors.white70,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? scheme.primary : Colors.white.withValues(alpha: 0.12),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.primary.withValues(alpha: 0.12),
      thumbColor: scheme.primary,
      overlayColor: Colors.white.withValues(alpha: 0.12),
      trackHeight: 5,
      valueIndicatorColor: const Color(0xFF333333),
    ),
    listTileTheme: ListTileThemeData(shape: RoundedRectangleBorder(borderRadius: radius12)),
    dividerTheme: DividerThemeData(color: Colors.white.withValues(alpha: 0.06), space: 1),
    dialogTheme: DialogThemeData(
      backgroundColor: look.sheet,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Device.isSoft ? 26 : 12),
        side: hairline,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: radius16, side: hairline),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: const Color(0xF22A2A2A),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      textStyle: const TextStyle(color: Colors.white, fontSize: 12.5),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: look.isVoltz ? const Color(0xFF2A2A2A) : look.sheet,
      contentTextStyle: appText(size: 14, color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: radius16),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(6),
      radius: const Radius.circular(3),
      thumbColor: WidgetStatePropertyAll(Colors.white.withValues(alpha: 0.18)),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.windows: transitions,
        TargetPlatform.linux: transitions,
        TargetPlatform.macOS: transitions,
        TargetPlatform.android: transitions,
      },
    ),
  );
}
