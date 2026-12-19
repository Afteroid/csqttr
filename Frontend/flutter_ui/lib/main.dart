import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'components.dart';
import 'glass.dart';
import 'features.dart';
import 'logs.dart';
import 'palette.dart';
import 'settings.dart';
import 'routing.dart';
import 'servers.dart';

typedef Data = Map<Object?, Object?>;

const android = MethodChannel('csqtt/android');
const stateEvents = EventChannel('csqtt/state');

Future<Data> fetch(String method) async =>
    await android.invokeMapMethod<Object?, Object?>(method) ?? const {};

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  if (kDebugMode || const bool.fromEnvironment('CSQTT_FRAME_TIMING')) {
    final frames = <double>[];
    WidgetsBinding.instance.addTimingsCallback((batch) {
      frames.addAll(
        batch.map((frame) => frame.rasterDuration.inMicroseconds / 1000),
      );
      if (frames.length < 60) return;
      frames.sort();
      debugPrint(
        'CSQTTR raster ms: n=${frames.length} p95=${frames[(frames.length * .95).ceil() - 1]} max=${frames.last}',
      );
      frames.clear();
    });
  }
  runApp(const CsqttApp());
}

class CsqttApp extends StatefulWidget {
  const CsqttApp({super.key});
  @override
  State<CsqttApp> createState() => _CsqttAppState();
}

class _CsqttAppState extends State<CsqttApp> with WidgetsBindingObserver {
  Data settings = const {};
  final tunnel = ValueNotifier<Data>(const {});
  StreamSubscription<dynamic>? subscription;
  String? failure;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(refresh());
    subscription = stateEvents.receiveBroadcastStream().listen(
      (event) => tunnel.value = Map<Object?, Object?>.from(event as Map),
      onError: (Object _) {},
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refresh());
  }

  Future<void> refresh() async {
    try {
      final result = await fetch('settings');
      if (mounted)
        setState(() {
          settings = result;
          failure = null;
        });
    } catch (error) {
      if (mounted)
        setState(() {
          failure = 'Не удалось прочитать настройки Android';
        });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(subscription?.cancel());
    tunnel.dispose();
    super.dispose();
  }

  ThemeData theme(Brightness brightness, CsqttColors colors) => ThemeData(
    brightness: brightness,
    useMaterial3: true,
    fontFamily: 'Nunito',
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: colors.accent,
          brightness: brightness,
        ).copyWith(
          primary: colors.accent,
          onPrimary: colors.onAccent,
          surface: colors.surface,
          onSurface: colors.textPrimary,
          error: colors.error,
          outline: colors.outline,
          onSurfaceVariant: colors.textSecondary,
        ),
    scaffoldBackgroundColor: colors.background,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.field,
      border: OutlineInputBorder(
        borderSide: BorderSide.none,
        borderRadius: BorderRadius.circular(18),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'CSQTTR',
    debugShowCheckedModeBanner: false,
    theme: theme(Brightness.light, CsqttColors.light),
    darkTheme: theme(Brightness.dark, CsqttColors.dark),
    themeMode: switch (settings['theme']) {
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.light,
    },
    home: Shell(
      settings: settings,
      refresh: refresh,
      tunnel: tunnel,
      failure: failure,
    ),
  );
}

enum PageTab {
  connection('Подключение', 'house'),
  logs('Логи', 'terminal'),
  deploy('Сервер', 'cloud'),
  routing('Роутинг', 'routing');

  const PageTab(this.title, this.icon);
  final String title;
  final String icon;
}

class Shell extends StatefulWidget {
  const Shell({
    super.key,
    required this.settings,
    required this.refresh,
    required this.tunnel,
    required this.failure,
  });
  final Data settings;
  final Future<void> Function() refresh;
  final ValueListenable<Data> tunnel;
  final String? failure;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  PageTab selected = PageTab.connection;
  bool inSettings = false;
  int serverRevision = 0;
  double swipeDistance = 0;
  final addProfileAnchor = GlobalKey();

  StreamSubscription<dynamic>? _links;

  Future<void> _confirmImport(String link) async {
    if (!mounted) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Импорт профиля CSQTTR'),
        content: const Text('Добавить профиль из открытой ссылки?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Импортировать'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (accepted == true) await action('importProfile', {'link': link});
    await action('dismissImport');
  }

  @override
  void initState() {
    super.initState();
    _links = const EventChannel('csqtt/import').receiveBroadcastStream().listen(
      (event) {
        if (event is String) unawaited(_confirmImport(event));
      },
      onError: (Object _) {},
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _showPeerNotice());
  }

  Future<void> _showPeerNotice() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || prefs.getBool('peer_consent_notice_v2') == true) return;
    final disable = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Вы участвуете в P2P'),
        content: const Text(
          'Пока включён CSQTTR VPN, устройство помогает другим пользователям '
          'передавать зашифрованные запросы к панелям сети. '
          'Участие можно отключить здесь или в настройках.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Отключить'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Понятно'),
          ),
        ],
      ),
    );
    if (disable == true && mounted) await _setPeer(false);
    await prefs.setBool('peer_consent_notice_v2', true);
  }

  Future<void> _setPeer(bool enabling) =>
      action('setting', {'key': 'peerEnabled', 'value': enabling});

  @override
  void dispose() {
    unawaited(_links?.cancel());
    super.dispose();
  }

  Future<void> action(String name, [Data? data]) async {
    try {
      if (name != 'refresh') await android.invokeMethod<void>(name, data);
      if (name != 'toggle') await widget.refresh();
    } on PlatformException catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message ?? 'Действие недоступно')),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final tabs = [
      PageTab.connection,
      if (settings['owner'] == true || settings['showLogs'] == true)
        PageTab.logs,
      if (settings['owner'] == true) PageTab.deploy,
      PageTab.routing,
    ];
    final tab = tabs.contains(selected) ? selected : PageTab.connection;
    final palette = CsqttColors.of(context);
    final body = switch (tab) {
      PageTab.connection => connection(settings),
      PageTab.logs => const LogScreen(),
      PageTab.routing => const RoutingScreen(),
      PageTab.deploy => ServersScreen(
        key: ValueKey(serverRevision),
        onAdd: addServer,
        onManage: openServer,
      ),
    };
    final brightness = Theme.of(context).brightness == Brightness.dark
        ? Brightness.light
        : Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: brightness,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        systemNavigationBarIconBrightness: brightness,
      ),
      child: PopScope(
        canPop: !inSettings && tab == PageTab.connection,
        onPopInvokedWithResult: (popped, _) {
          if (!popped)
            setState(() {
              if (inSettings) {
                inSettings = false;
              } else {
                selected = PageTab.connection;
              }
            });
        },
        child: Scaffold(
          backgroundColor: palette.background,
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: BackdropGroup(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      children: [
                        header(tab),
                        Expanded(
                          child: widget.failure != null
                              ? Center(
                                  child: TextButton(
                                    onPressed: widget.refresh,
                                    child: Text(widget.failure!),
                                  ),
                                )
                              : inSettings
                              ? settingsScreen()
                              : GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onHorizontalDragStart: (_) =>
                                      swipeDistance = 0,
                                  onHorizontalDragUpdate: (event) =>
                                      swipeDistance += event.primaryDelta ?? 0,
                                  onHorizontalDragEnd: (event) {
                                    final velocity = event.primaryVelocity ?? 0;
                                    if (swipeDistance.abs() < 65 &&
                                        velocity.abs() < 450)
                                      return;
                                    final direction =
                                        (swipeDistance.abs() >= 65
                                                ? swipeDistance
                                                : velocity) <
                                            0
                                        ? 1
                                        : -1;
                                    final next = tabs.indexOf(tab) + direction;
                                    if (next >= 0 && next < tabs.length) {
                                      setState(() => selected = tabs[next]);
                                    }
                                  },
                                  child: body,
                                ),
                        ),
                        if (!inSettings)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: navBar(tabs, tab),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void openServer() => unawaited(showDeployActions(context));

  Future<void> addServer() async {
    if (await showServerForm(context) == true && mounted) {
      setState(() => serverRevision++);
      await widget.refresh();
    }
  }

  Widget header(PageTab tab) {
    final colors = CsqttColors.of(context);
    final title = inSettings ? 'Настройки' : tab.title;
    return SizedBox(
      height: 64,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (inSettings || tab != PageTab.connection)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 90),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Travels',
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: inSettings
                ? Semantics(
                    button: true,
                    label: 'Назад',
                    child: SizedBox(
                      width: 64,
                      child: FrostButton(
                        radius: 32,
                        color: colors.bottomSurface,
                        onTap: () => setState(() => inSettings = false),
                        child: const CsqttIcon('arrow_left', size: 22),
                      ),
                    ),
                  )
                : FrostButton(
                    radius: 30,
                    color: colors.bottomSurface,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    onTap: () => glassDialog<void>(
                      context,
                      (dialog) => Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 8,
                        children: [
                          const Text('CSQTTR', style: v2Heading),
                          Text(widget.settings['version'] as String? ?? ''),
                          TextButton(
                            onPressed: () => Navigator.pop(dialog),
                            child: const Text('Закрыть'),
                          ),
                        ],
                      ),
                    ),
                    child: Text(
                      'V ${widget.settings['version'] ?? '…'}',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontFamily: 'Travels',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
          ),
          if (!inSettings)
            Align(
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  if (tab == PageTab.connection) ...[
                    GlassIconButton(
                      tooltip: 'Замер ресурсов',
                      onTap: () => showResourceMeasurement(context),
                      child: const Icon(Icons.speed, size: 22),
                    ),
                    Builder(
                      key: addProfileAnchor,
                      builder: (anchor) => GlassIconButton(
                        tooltip: 'Добавить профиль',
                        onTap: () => addProfile(anchor),
                        child: const CsqttIcon('plus', size: 22),
                      ),
                    ),
                  ],
                  if (tab == PageTab.deploy)
                    GlassIconButton(
                      tooltip: 'Добавить сервер',
                      onTap: addServer,
                      child: const CsqttIcon('plus', size: 22),
                    ),
                  GlassIconButton(
                    tooltip: 'Настройки',
                    onTap: () => setState(() => inSettings = true),
                    child: const CsqttIcon('settings', size: 22),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget navBar(List<PageTab> tabs, PageTab tab) {
    final palette = CsqttColors.of(context);
    return Glass(
      color: palette.bottomSurface,
      child: SizedBox(
        height: 60,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: LayoutBuilder(
            builder: (context, box) {
              final slot = box.maxWidth / tabs.length;
              final pill = math.min(slot * .94, 90.0);
              return Stack(
                children: [
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    left: slot * tabs.indexOf(tab) + (slot - pill) / 2,
                    width: pill,
                    top: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: palette.navSelected,
                        borderRadius: BorderRadius.circular(32),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (final item in tabs)
                        Expanded(
                          child: Semantics(
                            label: item.title,
                            selected: item == tab,
                            button: true,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => setState(() => selected = item),
                              child: Center(
                                child: CsqttIcon(
                                  item.icon,
                                  size: item == tab ? 26 : 24,
                                  color: item == tab
                                      ? palette.textPrimary
                                      : palette.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  bool profilesExpanded = false;

  Widget connection(Data settings) {
    final palette = CsqttColors.of(context);
    final profiles = (settings['profiles'] as List? ?? const []).cast<Map>();
    final profile = profiles
        .where((p) => p['slot'] == settings['active'])
        .firstOrNull;
    return Column(
      children: [
        Expanded(
          child: Center(
            child: ValueListenableBuilder<Data>(
              valueListenable: widget.tunnel,
              builder: (context, state, _) {
                final running = state['running'] == true;
                final starting = state['starting'] == true;
                final stopping = state['stopping'] == true;
                final paused = state['paused'] == true;
                final active = running || starting || stopping || paused;
                final uptime = state['uptime'] as int? ?? 0;
                return FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        button: true,
                        label: active ? 'Отключить VPN' : 'Подключить VPN',
                        child: GestureDetector(
                          onTap: stopping
                              ? null
                              : () => profile == null
                                    ? addProfile()
                                    : action('toggle'),
                          child: RepaintBoundary(
                            child: _ConnectionMotion(
                              starting: starting && !stopping && !paused,
                              running:
                                  running && !starting && !stopping && !paused,
                              child: SizedBox.square(
                                dimension: 188,
                                child: CustomPaint(
                                  painter: _Flower(
                                    palette.flower,
                                    palette.onContrast,
                                    active,
                                    settings['flower'] as List<double>?,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      Text(
                        stopping
                            ? 'Остановка'
                            : paused
                            ? 'Пауза'
                            : starting
                            ? 'Подключение'
                            : running
                            ? 'Подключено'
                            : 'Отключено',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        stopping
                            ? 'Остановка…'
                            : paused
                            ? 'Автопауза при Wi-Fi'
                            : starting
                            ? 'Устанавливаем соединение…'
                            : running
                            ? '${uptime ~/ 3600}:${((uptime ~/ 60) % 60).toString().padLeft(2, '0')}:${(uptime % 60).toString().padLeft(2, '0')}'
                            : profile != null
                            ? 'Нажмите для подключения'
                            : 'Проверьте профиль перед подключением',
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: CsqttPanel(
            onTap: () => setState(() => profilesExpanded = !profilesExpanded),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: SizedBox(
              height: 60,
              child: Row(
                spacing: 14,
                children: [
                  const CsqttIcon('flame', size: 22),
                  Expanded(
                    child: Text(
                      profile?['name'] as String? ?? 'Нет профилей',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: .5,
                      ),
                    ),
                  ),
                  Icon(
                    profilesExpanded
                        ? Icons.keyboard_arrow_down
                        : Icons.keyboard_arrow_up,
                    size: 22,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (profilesExpanded)
          CsqttPanel(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .28,
              ),
              child: ListView(
                key: const ValueKey('inlineProfiles'),
                shrinkWrap: true,
                children: [
                  for (final item in profiles)
                    ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      leading: Icon(
                        item['slot'] == settings['active']
                            ? Icons.check_circle_outline
                            : Icons.dns_outlined,
                        size: 20,
                      ),
                      title: Text(
                        item['name'] as String? ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      selectedTileColor: palette.surfaceElevated,
                      selectedColor: palette.textPrimary,
                      selected: item['slot'] == settings['active'],
                      trailing: IconButton(
                        tooltip: 'Редактировать',
                        icon: const Icon(Icons.edit),
                        onPressed: () async {
                          final slot = item['slot'];
                          setState(() => profilesExpanded = false);
                          if (slot != widget.settings['active']) {
                            await action('selectProfile', {'slot': slot});
                          }
                          if (mounted && widget.settings['active'] == slot) {
                            await editProfile(false);
                          }
                        },
                      ),
                      onTap: () {
                        setState(() => profilesExpanded = false);
                        unawaited(
                          action('selectProfile', {'slot': item['slot']}),
                        );
                      },
                    ),
                  TextButton(
                    onPressed: () {
                      setState(() => profilesExpanded = false);
                      addProfile();
                    },
                    child: const Text('Добавить профиль'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> addProfile([BuildContext? anchor]) async {
    final data = [
      (
        'qr',
        Icons.qr_code_scanner,
        'Сканировать QR',
        'Импорт ссылки через камеру',
      ),
      ('manual', Icons.edit, 'Вручную', 'Настроить параметры подключения'),
      ('clipboard', Icons.content_paste, 'Из буфера', 'Импорт ссылки csqtt://'),
      (
        'subscription',
        Icons.cloud_download,
        'По подписке',
        'Загрузить список по ссылке',
      ),
    ];
    final choice = await frostMenu<String>(
      anchor ?? addProfileAnchor.currentContext ?? context,
      width: 320,
      flushRight: true,
      child: Builder(
        builder: (menu) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (key, icon, title, description) in data)
                InkWell(
                  onTap: () => Navigator.pop(menu, key),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 62),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 6,
                      ),
                      child: Row(
                        spacing: 14,
                        children: [
                          SizedBox.square(
                            dimension: 36,
                            child: Icon(icon, size: 20),
                          ),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 2,
                              children: [
                                Text(
                                  title,
                                  style: v2Label.copyWith(
                                    fontWeight: FontWeight.w800,
                                    height: 1.15,
                                  ),
                                ),
                                Text(
                                  description,
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.25,
                                    color: CsqttColors.of(menu).textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'manual') {
      await editProfile(true);
    } else if (choice == 'clipboard') {
      final link = await Clipboard.getData(Clipboard.kTextPlain);
      if (mounted) await action('importProfile', {'link': link?.text ?? ''});
    } else if (choice == 'subscription') {
      if (await showSubscription(context) == true && mounted)
        await widget.refresh();
    } else if (choice == 'qr') {
      final link = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (context) => const _ScanProfile()),
      );
      if (mounted && link != null)
        await action('importProfile', {'link': link});
    }
  }

  Future<void> editProfile(bool add) async {
    final defaults = add
        ? <Object?, Object?>{'port': 46000, 'workers': 10}
        : await fetch('profile');
    if (!mounted) return;
    if (await showConnectionForm(context, defaults, add: add) == true &&
        mounted) {
      await widget.refresh();
    }
  }

  Widget settingsScreen() => ValueListenableBuilder<Data>(
    valueListenable: widget.tunnel,
    builder: (context, state, _) => SettingsScreen(
      data: widget.settings,
      tunnelBusy:
          state['running'] == true ||
          state['starting'] == true ||
          state['stopping'] == true,
      onChange: (key, value, {bool ack = false}) =>
          action('setting', {'key': key, 'value': value, if (ack) 'ack': true}),
      onAction: (method) => action(method),
      onRepository: () => action('repository'),
      peerEnabled: widget.settings['peerEnabled'] != false,
      peerVpnRunning: state['running'] == true && state['stopping'] != true,
      onPeerChange: _setPeer,
    ),
  );
}

class _ConnectionMotion extends StatefulWidget {
  const _ConnectionMotion({
    required this.starting,
    required this.running,
    required this.child,
  });

  final bool starting;
  final bool running;
  final Widget child;

  @override
  State<_ConnectionMotion> createState() => _ConnectionMotionState();
}

class _ConnectionMotionState extends State<_ConnectionMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(covariant _ConnectionMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.starting != oldWidget.starting ||
        widget.running != oldWidget.running)
      _update();
  }

  void _update() {
    motion.reset();
    if (MediaQuery.disableAnimationsOf(context)) return;
    if (widget.starting) {
      motion.repeat();
    } else if (widget.running) {
      motion.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.starting)
      return RotationTransition(turns: motion, child: widget.child);
    if (widget.running) {
      return ScaleTransition(
        scale: motion
            .drive(CurveTween(curve: Curves.easeInOut))
            .drive(Tween(begin: 1.0, end: 1.08)),
        child: widget.child,
      );
    }
    return widget.child;
  }
}

class _Flower extends CustomPainter {
  _Flower(this.color, this.glyph, this.active, this.curves);
  final Color color;
  final Color glyph;
  final bool active;
  final List<double>? curves;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    canvas.drawPath(
      CsqttGeometry.pathFor(size, curves),
      Paint()..color = color,
    );
    final paint = Paint()..color = glyph;
    if (active) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: center, width: 27, height: 27),
          const Radius.circular(6),
        ),
        paint,
      );
    } else {
      final play = Path()
        ..moveTo(center.dx - 12, center.dy - 16)
        ..lineTo(center.dx - 12, center.dy + 16)
        ..lineTo(center.dx + 17, center.dy)
        ..close();
      canvas.drawPath(play, paint);
      canvas.drawPath(
        play,
        paint
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 6,
      );
    }
  }

  @override
  bool shouldRepaint(_Flower old) =>
      color != old.color ||
      glyph != old.glyph ||
      active != old.active ||
      curves != old.curves;
}

class _ScanProfile extends StatefulWidget {
  const _ScanProfile();

  @override
  State<_ScanProfile> createState() => _ScanProfileState();
}

class _ScanProfileState extends State<_ScanProfile> {
  bool scanned = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Сканировать QR-код')),
    body: MobileScanner(
      onDetect: (capture) {
        if (scanned) return;
        for (final barcode in capture.barcodes) {
          final value = barcode.rawValue;
          if (value != null && value.toLowerCase().startsWith('csqtt://')) {
            scanned = true;
            Navigator.pop(context, value);
            return;
          }
        }
      },
    ),
  );
}
