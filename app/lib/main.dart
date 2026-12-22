import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'pages/addons_page.dart';
import 'pages/dashboard_page.dart';
import 'pages/home_page.dart';
import 'pages/settings_page.dart';
import 'pages/trackers_page.dart';
import 'src/rust/api/app.dart' as core;
import 'src/rust/api/trackers.dart' as trackers_api;
import 'src/rust/frb_generated.dart';
import 'util/device.dart';
import 'util/paced_binding.dart';
import 'util/tv.dart';
import 'widgets/app_update.dart';
import 'widgets/common.dart';
import 'widgets/frame_meter.dart';
import 'widgets/intro.dart';
import 'widgets/side_nav.dart';

Future<void> main() async {
  PacedBinding.ensureInitialized();
  // Inicializa o player de vídeo (libmpv).
  MediaKit.ensureInitialized();
  // Carrega a biblioteca Rust (rust_lib_app.dll no Windows) antes da interface.
  await RustLib.init();
  await Device.init();
  final dir = Device.filesDir;
  if (dir != null) core.setDataDir(path: dir);
  loadFluidity();
  runApp(const VoltzApp());
}

final _tvTraversal = TvTraversalPolicy();

const _accent = accent;
const _background = Color(0xFF0B0C10);
const _surface = Color(0xFF15161D);

ThemeData _theme() {
  final scheme = ColorScheme.fromSeed(seedColor: _accent, brightness: Brightness.dark).copyWith(
    primary: _accent,
    onPrimary: Colors.white,
    surface: _background,
    surfaceContainerLow: _surface,
    surfaceContainer: const Color(0xFF17181F),
    surfaceContainerHigh: const Color(0xFF1D1E27),
  );
  const transitions = ZoomPageTransitionsBuilder();
  final radius12 = BorderRadius.circular(12);
  final radius16 = BorderRadius.circular(16);
  const stadium = StadiumBorder();
  final hairline = BorderSide(color: Colors.white.withValues(alpha: 0.07));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: _background,
    splashFactory: Device.isTv ? NoSplash.splashFactory : InkSparkle.splashFactory,
    appBarTheme: const AppBarTheme(
      backgroundColor: _background,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: _surface,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: hairline),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide.none,
      backgroundColor: Colors.white.withValues(alpha: 0.06),
      selectedColor: _accent.withValues(alpha: 0.3),
    ),
    // Campos: preenchidos, cantos arredondados, sem borda (só um brilho ao focar).
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.05),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      border: OutlineInputBorder(borderRadius: radius16, borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: radius16, borderSide: hairline),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius16,
        borderSide: const BorderSide(color: _accent, width: 1.5),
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
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: stadium,
        side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: stadium,
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(shape: const CircleBorder())),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: stadium,
        side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        selectedBackgroundColor: _accent.withValues(alpha: 0.28),
        selectedForegroundColor: Colors.white,
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Colors.white : Colors.white70,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? _accent : Colors.white.withValues(alpha: 0.12),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: _accent,
      inactiveTrackColor: Colors.white.withValues(alpha: 0.12),
      thumbColor: Colors.white,
      overlayColor: _accent.withValues(alpha: 0.2),
      trackHeight: 5,
      valueIndicatorColor: const Color(0xFF2A2B36),
    ),
    listTileTheme: ListTileThemeData(shape: RoundedRectangleBorder(borderRadius: radius12)),
    dividerTheme: DividerThemeData(color: Colors.white.withValues(alpha: 0.06), space: 1),
    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xFF17181F),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26), side: hairline),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: const Color(0xFF1D1E27),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: radius16, side: hairline),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: const Color(0xF21E1F28),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      textStyle: const TextStyle(color: Colors.white, fontSize: 12.5),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFF22232D),
      contentTextStyle: const TextStyle(color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: radius16),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: _accent),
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

/// Contorno branco no botão em foco: na TV, a única pista de onde se está.
ThemeData _tvTheme(ThemeData base) {
  final ring = WidgetStateProperty.resolveWith<BorderSide?>(
    (s) => s.contains(WidgetState.focused) ? const BorderSide(color: Colors.white, width: 2.5) : null,
  );
  ButtonStyle withRing(ButtonStyle? s) => ButtonStyle(side: ring).merge(s?.copyWith(side: ring));
  return base.copyWith(
    focusColor: Colors.white.withValues(alpha: 0.24),
    filledButtonTheme: FilledButtonThemeData(style: withRing(base.filledButtonTheme.style)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: withRing(base.outlinedButtonTheme.style)),
    textButtonTheme: TextButtonThemeData(style: withRing(base.textButtonTheme.style)),
    iconButtonTheme: IconButtonThemeData(style: withRing(base.iconButtonTheme.style)),
  );
}

class VoltzApp extends StatelessWidget {
  const VoltzApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Voltz',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: _theme(),
      darkTheme: _theme(),
      // No desktop, deixa arrastar listas com o mouse (além da roda e das setas).
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        dragDevices: {PointerDeviceKind.touch, PointerDeviceKind.mouse, PointerDeviceKind.trackpad},
      ),
      // TV: nos campos de texto, ▲/▼ do controle saem do campo (senão o foco
      // fica preso), e o item em foco ganha um contorno claro.
      builder: (context, child) => FrameMeter(
        child: !Device.isTv
            ? child!
            : Shortcuts(
                shortcuts: const {
                  SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(
                    TraversalDirection.up,
                    ignoreTextFields: false,
                  ),
                  SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(
                    TraversalDirection.down,
                    ignoreTextFields: false,
                  ),
                },
                child: Theme(
                  data: _tvTheme(Theme.of(context)),
                  child: FocusTraversalGroup(policy: _tvTraversal, child: child!),
                ),
              ),
      ),
      home: const Intro(child: AppShell()),
    );
  }
}

/// As áreas do app: barra lateral no computador, na TV e no celular deitado;
/// menu embaixo no celular em pé.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

const _navItems = [
  NavItem(Icons.home_outlined, Icons.home_rounded, 'Início'),
  NavItem(Icons.extension_outlined, Icons.extension_rounded, 'Addons'),
  NavItem(Icons.hub_outlined, Icons.hub_rounded, 'Trackers'),
  NavItem(Icons.insights_outlined, Icons.insights_rounded, 'Painel'),
  NavItem(Icons.settings_outlined, Icons.settings_rounded, 'Ajustes'),
];
const _trackersTab = 2;
const _dashboardTab = 3;

class _AppShellState extends State<AppShell> {
  int _index = 0;
  int? _trackerCount; // painel da barra lateral

  @override
  void initState() {
    super.initState();
    _refreshTrackerCount();
    // Depois da abertura e da Home carregarem.
    _updateTimer = Timer(const Duration(seconds: 6), () => offerAppUpdate(context));
  }

  Timer? _updateTimer;

  @override
  void dispose() {
    _updateTimer?.cancel();
    super.dispose();
  }

  /// Lido do disco pelo core (sem rede): barato, então atualiza a cada troca de aba.
  Future<void> _refreshTrackerCount() async {
    try {
      final status = await trackers_api.trackerStatus();
      if (mounted) setState(() => _trackerCount = status.total);
    } catch (_) {
      // O painel é só informativo; a aba Trackers mostra o erro, se houver.
    }
  }

  // Muda ao abrir o Painel: ele relê as sessões.
  int _dashboardRevision = 0;

  final _visited = {0};

  void _select(int i) {
    setState(() {
      _index = i;
      _visited.add(i);
      if (i == _dashboardTab) _dashboardRevision++;
    });
    _refreshTrackerCount();
  }

  // Muda quando addons são instalados/removidos: recria a tela inicial
  // para ela buscar os catálogos de novo.
  int _addonsRevision = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomePage(key: ValueKey(_addonsRevision)),
      AddonsPage(onChanged: () => setState(() => _addonsRevision++)),
      const TrackerStatusPage(),
      DashboardPage(key: ValueKey(_dashboardRevision)),
      const SettingsPage(),
    ];
    final compact = isCompact(context);
    final body = Stack(
      fit: StackFit.expand,
      children: [
        // Todas as abas ficam vivas (mantêm busca e rolagem); só a visível
        // aparece, com fade na troca. A tela inicial ocupa a largura toda
        // (o destaque passa por baixo da barra); as outras começam depois dela.
        // Cada uma só é montada na primeira visita: a abertura fica mais leve.
        for (var i = 0; i < pages.length; i++)
          if (_visited.contains(i))
            IgnorePointer(
              key: ValueKey(i),
              ignoring: i != _index,
              // Aba escondida também não recebe foco (Tab / controle da TV).
              child: ExcludeFocus(
                excluding: i != _index,
                child: AnimatedOpacity(
                  opacity: i == _index ? 1 : 0,
                  duration: Motion.medium,
                  curve: Motion.curve,
                  child: TickerMode(
                    enabled: i == _index,
                    child: i == 0 || compact
                        ? pages[i]
                        : Padding(
                            padding: const EdgeInsets.only(left: SideNav.width),
                            child: pages[i],
                          ),
                  ),
                ),
              ),
            ),
        if (!compact)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: SideNav(
              items: _navItems,
              selected: _index,
              onSelect: _select,
              trackerCount: _trackerCount,
              trackersIndex: _trackersTab,
            ),
          ),
      ],
    );
    return Scaffold(
      // Celular deitado: não deixa o recorte da câmera cobrir o menu.
      body: SafeArea(top: false, bottom: false, child: body),
      bottomNavigationBar: !compact
          ? null
          : NavigationBar(
              height: 64,
              backgroundColor: const Color(0xFF101118),
              surfaceTintColor: Colors.transparent,
              indicatorColor: accent.withValues(alpha: 0.28),
              selectedIndex: _index,
              onDestinationSelected: _select,
              destinations: [
                for (final item in _navItems)
                  NavigationDestination(
                    icon: Icon(item.icon, color: Colors.white60),
                    selectedIcon: Icon(item.selectedIcon, color: Colors.white),
                    label: item.label,
                  ),
              ],
            ),
    );
  }
}
