import 'dart:async';
import 'dart:io' show HttpOverrides;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart' show LogicalKeyboardKey, SystemNavigator;
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'pages/account_page.dart';
import 'pages/addons_page.dart';
import 'pages/dashboard_page.dart';
import 'pages/home_page.dart';
import 'pages/settings_page.dart';
import 'pages/trackers_page.dart';
import 'player/account_sync.dart';
import 'src/rust/api/app.dart' as core;
import 'src/rust/api/trackers.dart' show trackerStatus;
import 'src/rust/frb_generated.dart';
import 'util/device.dart';
import 'util/paced_binding.dart';
import 'util/safe_dns.dart';
import 'util/scroll_bench.dart';
import 'util/tv.dart';
import 'util/update_schedule.dart';
import 'widgets/app_update.dart';
import 'widgets/common.dart';
import 'widgets/frame_meter.dart';
import 'widgets/intro.dart';
import 'widgets/search_field.dart';
import 'widgets/side_nav.dart';
import 'widgets/top_nav.dart';
import 'widgets/tv_nav.dart';
import 'util/fonts.dart';

Future<void> main(List<String> args) async {
  PacedBinding.ensureInitialized();
  // Inicializa o player de vídeo (libmpv).
  MediaKit.ensureInitialized();
  // Carrega a biblioteca Rust (rust_lib_app.dll no Windows) antes da interface.
  await RustLib.init();
  await Device.init();
  final dir = Device.filesDir;
  if (dir != null) core.setDataDir(path: dir);
  HttpOverrides.global = SafeDnsOverrides((host) => core.resolveHost(host: host));
  loadFluidity();
  loadUpdateMode();
  // O padrão (100 MB) não segura todas as fileiras, e as capas abririam de novo.
  if (!Device.isAndroid) PaintingBinding.instance.imageCache.maximumSizeBytes = 200 << 20;
  final bench = ScrollBench.fromArgs(args);
  if (bench != null) {
    updateMode.value = UpdateMode.manual; // nenhum aviso no meio da medição
    bench.run();
  } else {
    // A primeira chamada liga a renovação automática da lista de trackers. Sem
    // isso, um app recém-instalado não teria lista para medir as fontes.
    trackerStatus().then((_) {}, onError: (_) {});
    AccountSync.instance.start();
  }
  runApp(bench?.empty ?? false ? const BenchList() : const VoltzApp());
}

final _tvTraversal = TvTraversalPolicy();

const _background = Color(0xFF141414);
const _surface = Color(0xFF1C1C1C);

ThemeData _theme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF808080),
        brightness: Brightness.dark,
        dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
      ).copyWith(
        primary: Colors.white,
        onPrimary: _background,
        surface: _background,
        surfaceContainerLow: _surface,
        surfaceContainer: const Color(0xFF1E1E1E),
        surfaceContainerHigh: const Color(0xFF262626),
      );
  const transitions = ZoomPageTransitionsBuilder();
  final radius12 = BorderRadius.circular(corner(12));
  final radius16 = BorderRadius.circular(corner(16));
  final OutlinedBorder stadium = Device.isSoft
      ? const StadiumBorder()
      : RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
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
        (s) => s.contains(WidgetState.selected) ? _background : Colors.white70,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Colors.white : Colors.white.withValues(alpha: 0.12),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: Colors.white,
      inactiveTrackColor: Colors.white.withValues(alpha: 0.12),
      thumbColor: Colors.white,
      overlayColor: Colors.white.withValues(alpha: 0.12),
      trackHeight: 5,
      valueIndicatorColor: const Color(0xFF333333),
    ),
    listTileTheme: ListTileThemeData(shape: RoundedRectangleBorder(borderRadius: radius12)),
    dividerTheme: DividerThemeData(color: Colors.white.withValues(alpha: 0.06), space: 1),
    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xFF1E1E1E),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Device.isSoft ? 26 : 12),
        side: hairline,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: const Color(0xFF262626),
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
      backgroundColor: const Color(0xFF2A2A2A),
      contentTextStyle: appText(size: 14, color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: radius16),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: Colors.white),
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

/// TV: vista do sofá e usada só com o controle. O botão em foco fica branco com
/// texto escuro, e nenhum outro (ver [FocusTile]).
ThemeData _tvTheme(ThemeData base) {
  ButtonStyle tv(ButtonStyle? style, Color rest) {
    final fg = WidgetStateProperty.resolveWith<Color?>(
      (s) => s.contains(WidgetState.focused)
          ? _background
          : s.contains(WidgetState.disabled)
          ? Colors.white38
          : Colors.white,
    );
    return ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.focused)
            ? Colors.white
            : s.contains(WidgetState.selected)
            ? Colors.white.withValues(alpha: 0.24)
            : rest,
      ),
      foregroundColor: fg,
      iconColor: fg,
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      // Um botão branco sozinho parece só um botão comum: o anel afastado em
      // volta é que diz que o controle está nele.
      side: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.focused)
            ? const BorderSide(color: Colors.white, width: 2.5, strokeAlign: 5)
            : style?.side?.resolve(s),
      ),
    ).merge(style);
  }

  final filled = Colors.white.withValues(alpha: 0.16);
  return base.copyWith(
    focusColor: Colors.white.withValues(alpha: 0.3),
    filledButtonTheme: FilledButtonThemeData(style: tv(base.filledButtonTheme.style, filled)),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: tv(base.outlinedButtonTheme.style, Colors.transparent),
    ),
    textButtonTheme: TextButtonThemeData(style: tv(base.textButtonTheme.style, Colors.transparent)),
    iconButtonTheme: IconButtonThemeData(style: tv(base.iconButtonTheme.style, Colors.transparent)),
  );
}

class VoltzApp extends StatelessWidget {
  const VoltzApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VoltzCine',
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
                  child: FocusTraversalGroup(
                    policy: _tvTraversal,
                    child: OkOnce(child: child!),
                  ),
                ),
              ),
      ),
      home: const Intro(child: AppShell()),
    );
  }
}

/// As áreas do app: menu no topo no computador, em tablets, emuladores e na TV; barra lateral no celular deitado;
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
// TV: Trackers e Estatísticas moram em Ajustes, e a busca é uma barra no menu.
const _tvItems = [
  NavItem(Icons.home_outlined, Icons.home_rounded, 'Início'),
  NavItem(Icons.extension_outlined, Icons.extension_rounded, 'Addons'),
  NavItem(Icons.settings_outlined, Icons.settings_rounded, 'Ajustes'),
];
const _tvTabs = [0, 1, _settingsTab];
const _dashboardTab = 3;
const _settingsTab = 4;

class _AppShellState extends State<AppShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _updates = AppUpdateWatcher(context);
    AccountSync.instance.addonsRevision.addListener(_onAddonsSynced);
    // Depois da animação de abertura, e antes do aviso de versão nova.
    _invite = Timer(const Duration(milliseconds: 2400), () {
      if (!mounted || !AccountSync.instance.shouldInvite) return;
      if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
      showAccountLogin(context, invite: true);
    });
  }

  late final AppUpdateWatcher _updates;
  late final Timer _invite;

  /// Outro aparelho mudou os addons: a tela inicial e a de addons recomeçam.
  void _onAddonsSynced() {
    if (mounted) setState(() => _home = GlobalKey());
  }

  @override
  void dispose() {
    _updates.dispose();
    _invite.cancel();
    AccountSync.instance.addonsRevision.removeListener(_onAddonsSynced);
    _search.dispose();
    _homeScrolled.dispose();
    _tvScrolled.dispose();
    super.dispose();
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
  }

  // Muda quando addons são instalados/removidos: recria a tela inicial
  // para ela buscar os catálogos de novo.
  var _home = GlobalKey<HomePageState>();

  // Computador: a busca fica no menu e vale em qualquer aba.
  final _search = TextEditingController();
  final _homeScrolled = ValueNotifier(false);
  static final _solid = ValueNotifier(true);

  final _tvNav = GlobalKey<TvNavState>();
  final _tvScrolled = ValueNotifier(false);

  /// TV: o menu some quando a lista principal do Início (ou da busca) rola.
  bool _onHomeMetrics(ScrollMetrics m, int depth) {
    if (depth == 0 && m.axis == Axis.vertical) _tvScrolled.value = m.pixels > 40;
    return false;
  }

  Future<void> _onTvSelect(int i) async {
    final tab = _tvTabs[i];
    if (tab == 0) _home.currentState?.goTop();
    _select(tab);
    // A tela nova precisa existir antes de receber o foco.
    // No Início, a volta ao topo também.
    await Future<void>.delayed(tab > 0 ? const Duration(milliseconds: 120) : Motion.slow);
    if (mounted) _tvNav.currentState?.leave();
  }

  void _onTvTyping(String text) {
    if (_index != 0 && text.isNotEmpty) _select(0);
    _home.currentState?.onTyping(text);
  }

  /// Com os resultados na tela, o foco desce para eles.
  Future<void> _onTvSearch(String text) async {
    if (_index != 0) _select(0);
    await _home.currentState?.submit(text);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (mounted && (_home.currentState?.searching ?? false)) _tvNav.currentState?.leave();
  }

  /// Voltar na TV: fecha o teclado, sai da busca, vai ao Início, abre o menu e só então fecha.
  void _onTvBack() {
    final nav = _tvNav.currentState;
    if (nav?.stopEditing() ?? false) return;
    if (_index != 0) {
      _select(0);
      // O menu precisa saber da aba nova antes de receber o foco.
      WidgetsBinding.instance.addPostFrameCallback((_) => nav?.focus());
    } else if (_home.currentState?.searching ?? false) {
      _home.currentState!.clearSearch();
      nav?.focus();
    } else if (nav != null && !nav.focused) {
      _home.currentState?.goTop();
      nav.focus();
    } else {
      SystemNavigator.pop();
    }
  }

  Widget _topNav() {
    return TopNav(
      items: {0: _navItems[0], 1: _navItems[1], _settingsTab: _navItems[_settingsTab]},
      selected: _index,
      onSelect: (i) {
        if (i == 0 && _index == 0) _home.currentState?.goTop();
        _select(i);
      },
      solid: _index == 0 ? _homeScrolled : _solid,
      search: (overImage) => SearchField(
        controller: _search,
        // Sobre a imagem, translúcida: é o que deixa o desfoque aparecer.
        fill: overImage ? const Color(0x99383838) : const Color(0xFF2C2C2C),
        onChanged: (t) {
          if (_index != 0 && t.isNotEmpty) _select(0);
          _home.currentState?.onTyping(t);
        },
        onSubmitted: (t) {
          if (_index != 0 && t.isNotEmpty) _select(0);
          _home.currentState?.submit(t);
        },
        onClear: () => _home.currentState?.clearSearch(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    final desktop = isWide(context);
    // Janela estreitada em Trackers ou Painel e alargada: no computador, moram em Ajustes.
    if (desktop && (_index == 2 || _index == _dashboardTab)) {
      _index = _settingsTab;
      _visited.add(_settingsTab);
    }
    final pages = [
      if (Device.isTv)
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) => _onHomeMetrics(n.metrics, n.depth),
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) => _onHomeMetrics(n.metrics, n.depth),
            child: HomePage(key: _home, search: _search, showTopBar: false),
          ),
        )
      else
        HomePage(
          key: _home,
          search: Device.isSoft ? null : _search,
          scrolled: Device.isSoft ? null : _homeScrolled,
          showTopBar: compact || Device.isPhone && !desktop,
        ),
      AddonsPage(
        key: ValueKey('addons ${AccountSync.instance.addonsRevision.value}'),
        onChanged: () {
          AccountSync.instance.changed();
          setState(() {
            _home = GlobalKey();
            _search.clear();
          });
        },
      ),
      const TrackerStatusPage(),
      DashboardPage(key: ValueKey(_dashboardRevision)),
      SettingsPage(onReloadCatalogs: Device.isPhone && !desktop ? null : () => _home.currentState?.refresh()),
    ];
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
                            padding: desktop
                                ? EdgeInsets.only(top: TopNav.height + MediaQuery.paddingOf(context).top)
                                : Device.isTv
                                ? const EdgeInsets.only(top: TvNav.height)
                                : const EdgeInsets.only(left: SideNav.width),
                            // A barra de status já está nesse recuo.
                            child: MediaQuery.removePadding(
                              context: context,
                              removeTop: desktop,
                              child: pages[i],
                            ),
                          ),
                  ),
                ),
              ),
            ),
        if (desktop)
          Positioned(left: 0, right: 0, top: 0, child: _topNav())
        else if (Device.isTv)
          Positioned(
            left: 0,
            top: 0,
            right: 0,
            child: ValueListenableBuilder(
              valueListenable: _tvScrolled,
              builder: (context, scrolled, _) => TvNav(
                key: _tvNav,
                items: _tvItems,
                selected: _tvTabs.indexOf(_index),
                hidden: _index == 0 && scrolled,
                search: _search,
                onTyping: _onTvTyping,
                onSubmit: _onTvSearch,
                onSelect: _onTvSelect,
                onLeave: () {
                  if (_index == 0) return _home.currentState?.enterFromMenu() ?? false;
                  final sections = _index == _settingsTab ? tvSections.currentState : null;
                  sections?.selectedNode.requestFocus();
                  return sections != null;
                },
              ),
            ),
          )
        else if (!compact)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: SideNav(items: _navItems, selected: _index, onSelect: _select),
          ),
      ],
    );
    return PopScope(
      canPop: !Device.isTv,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onTvBack();
      },
      child: Scaffold(
        // Celular deitado: não deixa o recorte da câmera cobrir o menu.
        body: SafeArea(top: false, bottom: false, child: body),
        bottomNavigationBar: !compact
            ? null
            : NavigationBar(
                height: 64,
                backgroundColor: const Color(0xFF1A1A1A),
                surfaceTintColor: Colors.transparent,
                indicatorColor: Colors.white.withValues(alpha: 0.14),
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
      ),
    );
  }
}
