import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'components.dart';
import 'glass.dart';
import 'features.dart';
import 'logs.dart';
import 'palette.dart';
import 'settings.dart';
import 'routing.dart';
import 'servers.dart';
import 'panel_peer.dart';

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
  servers('Серверы', 'dns'),
  logs('Логи', 'terminal'),
  deploy('Деплой', 'cloud'),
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
  final addProfileAnchor = GlobalKey();
  PanelPeerVolunteer? _peerVolunteer;

  @override
  void initState() {
    super.initState();
    widget.tunnel.addListener(_syncPeer);
    WidgetsBinding.instance.addPostFrameCallback((_) => _showPeerNotice());
  }

  Future<void> _showPeerNotice() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || prefs.getBool('peer_consent_notice_v1') == true) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('P2P для управления панелью'),
          content: const Text(
            'Ретрансляция выключена. Если включить её в настройках, ваше устройство сможет пересылать зашифрованные запросы к одной заранее указанной панели, только пока включён CSQTTR VPN. Это может расходовать трафик; выключить можно в любой момент.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Понятно'),
            ),
          ],
        ),
      );
      await prefs.setBool('peer_consent_notice_v1', true);
    } catch (_) {
      /* A missing prefs service must not block launch. */
    }
  }

  void _syncPeer() => _peerVolunteer?.update(
    enabled: true,
    vpnRunning:
        widget.tunnel.value['running'] == true &&
        widget.tunnel.value['stopping'] != true,
  );

  Future<void> _setPeer(bool enabling) async {
    if (!enabling) {
      setState(() {
        _peerVolunteer?.close();
        _peerVolunteer = null;
      });
      return;
    }
    final v = await showVolunteerPeerConfig(context);
    if (!mounted || v == null) {
      v?.close();
      return;
    }
    setState(() {
      _peerVolunteer?.close();
      _peerVolunteer = v;
    });
    _syncPeer();
  }

  @override
  void dispose() {
    widget.tunnel.removeListener(_syncPeer);
    _peerVolunteer?.close();
    super.dispose();
  }

  Future<void> action(String name, [Data? data]) async {
    try {
      await android.invokeMethod<void>(name, data);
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
      if (settings['owner'] == true) PageTab.servers,
      if (settings['owner'] == true || settings['showLogs'] == true)
        PageTab.logs,
      if (settings['owner'] == true) PageTab.deploy,
      PageTab.routing,
    ];
    final tab = tabs.contains(selected) ? selected : PageTab.connection;
    final palette = CsqttColors.of(context);
    final body = switch (tab) {
      PageTab.connection => connection(settings),
      PageTab.servers => ServersScreen(onAdd: addServer),
      PageTab.logs => const LogScreen(),
      PageTab.routing => const RoutingScreen(),
      PageTab.deploy => DeployScreen(
        key: ValueKey(serverRevision),
        onOpen: openServer,
        onAdd: addServer,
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
                              : body,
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

  void openServer() => unawaited(action('native', {'destination': 'deploy'}));

  Future<void> addServer() async {
    if (await showServerForm(context) == true && mounted) {
      setState(() => serverRevision++);
      await widget.refresh();
    }
  }

  Widget header(PageTab tab) {
    final colors = CsqttColors.of(context);
    final title = inSettings
        ? 'Настройки'
        : tab == PageTab.deploy
        ? 'Сервер'
        : tab.title;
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
                      const SizedBox(height: 28),
                      Text(
                        active ? 'Подключено' : 'Отключено',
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
                            : starting && !running
                            ? 'Подключение…'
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
                      title: Text(item['name'] as String? ?? ''),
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
      await action('native', {'destination': choice});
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
      onNative: (destination) =>
          unawaited(action('native', {'destination': destination})),
      onRepository: () => action('repository'),
      peerEnabled: _peerVolunteer != null,
      peerVpnRunning: state['running'] == true && state['stopping'] != true,
      onPeerChange: _setPeer,
    ),
  );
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

class DeployScreen extends StatefulWidget {
  const DeployScreen({super.key, required this.onOpen, required this.onAdd});
  final VoidCallback onOpen;
  final VoidCallback onAdd;
  @override
  State<DeployScreen> createState() => _DeployScreenState();
}

class _DeployScreenState extends State<DeployScreen> {
  late final server = fetch('server');

  @override
  Widget build(BuildContext context) {
    final colors = CsqttColors.of(context);
    return FutureBuilder<Data>(
      future: server,
      builder: (context, result) {
        final data = result.data;
        if (data != null &&
            data['host'] is String &&
            (data['host']! as String).isNotEmpty) {
          return ListView(
            children: [
              CsqttPanel(
                onTap: widget.onOpen,
                padding: const EdgeInsets.all(16),
                child: Row(
                  spacing: 14,
                  children: [
                    Icon(Icons.dns_outlined, color: colors.accent),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            data['name'] as String? ?? 'Сервер',
                            style: v2Heading,
                          ),
                          Text(
                            data['host']! as String,
                            style: TextStyle(color: colors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, size: 18),
                  ],
                ),
              ),
            ],
          );
        }
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.accentSoft,
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(
                  dimension: 68,
                  child: Icon(
                    Icons.dns_outlined,
                    size: 28,
                    color: colors.accent,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Сервер не добавлен',
                style: v2Heading,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                'Добавьте данные VPS для деплоя и управления',
                style: TextStyle(fontSize: 14, color: colors.textSecondary),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 36),
              FrostButton(
                height: 54,
                radius: 14,
                color: colors.accent,
                onTap: widget.onAdd,
                padding: const EdgeInsets.symmetric(horizontal: 26),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 10,
                  children: [
                    Icon(Icons.add, size: 20, color: colors.onAccent),
                    Text(
                      'Добавить сервер',
                      style: v2Label.copyWith(
                        color: colors.onAccent,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
