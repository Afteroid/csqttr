import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'components.dart';
import 'glass.dart';
import 'features.dart';
import 'logs.dart';
import 'palette.dart';
import 'settings.dart';
import 'routing.dart';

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
      if (settings['owner'] == true)
        PageTab.servers,
      if (settings['owner'] == true || settings['showLogs'] == true)
        PageTab.logs,
      if (settings['owner'] == true) PageTab.deploy,
      PageTab.routing,
    ];
    final tab = tabs.contains(selected) ? selected : PageTab.connection;
    final palette = CsqttColors.of(context);
    final body = switch (tab) {
      PageTab.connection => connection(settings),
      PageTab.servers => ServersScreen(),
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
            onTap: () => chooseProfile(profiles),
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
                  const Icon(Icons.keyboard_arrow_up, size: 22),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> chooseProfile(List<Map> profiles) => glassDialog<void>(
    context,
    (dialog) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Профили',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final profile in profiles)
                ListTile(
                  title: Text(profile['name'] as String? ?? ''),
                  selected: profile['slot'] == widget.settings['active'],
                  trailing: IconButton(
                    tooltip: 'Редактировать',
                    icon: const Icon(Icons.edit),
                    onPressed: () async {
                      final slot = profile['slot'];
                      Navigator.pop(dialog);
                      if (slot != widget.settings['active'])
                        await action('selectProfile', {'slot': slot});
                      if (mounted && widget.settings['active'] == slot)
                        await editProfile(false);
                    },
                  ),
                  onTap: () {
                    Navigator.pop(dialog);
                    unawaited(
                      action('selectProfile', {'slot': profile['slot']}),
                    );
                  },
                ),
            ],
          ),
        ),
        TextButton(
          onPressed: () {
            Navigator.pop(dialog);
            addProfile();
          },
          child: const Text('Добавить профиль'),
        ),
      ],
    ),
  );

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

class ServersScreen extends StatefulWidget {
  const ServersScreen({super.key});
  @override
  State<ServersScreen> createState() => _ServersScreenState();
}

class _ServersScreenState extends State<ServersScreen> {
  List<Map<String, dynamic>> groups = const [];
  String? activeGroupId;
  bool loading = true;
  String? error;
  final nameCtrl = TextEditingController();
  final hostCtrl = TextEditingController();
  final portCtrl = TextEditingController(text: '22');
  final loginCtrl = TextEditingController(text: 'root');
  final durationCtrl = TextEditingController(text: '0');
  String? editingId;
  bool showForm = false;

  @override
  void initState() {
    super.initState();
    loadServers();
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    hostCtrl.dispose();
    portCtrl.dispose();
    loginCtrl.dispose();
    durationCtrl.dispose();
    super.dispose();
  }

  Future<void> loadServers() async {
    try {
      final result = await fetch('servers');
      if (!mounted) return;
      setState(() {
        groups = (result['groups'] as List? ?? const [])
            .cast<Map>()
            .map<Map<String, dynamic>>((e) => Map<String, dynamic>.from(e))
            .toList();
        activeGroupId = result['activeGroupId'] as String?;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = e.toString();
        loading = false;
      });
    }
  }

  void _startEdit({String? id, Map<String, dynamic>? g}) {
    editingId = id;
    nameCtrl.text = g?['name'] ?? '';
    hostCtrl.text = g?['host'] ?? '';
    portCtrl.text = (g?['port'] ?? 22).toString();
    loginCtrl.text = g?['login'] ?? 'root';
    durationCtrl.text = (g?['duration'] ?? 0).toString();
    setState(() => showForm = true);
  }

  void _cancelForm() {
    editingId = null;
    nameCtrl.clear();
    hostCtrl.clear();
    portCtrl.text = '22';
    loginCtrl.text = 'root';
    durationCtrl.text = '0';
    setState(() => showForm = false);
  }

  Future<void> _saveGroup() async {
    final name = nameCtrl.text.trim();
    if (name.isEmpty) return;
    final host = hostCtrl.text.trim();
    if (host.isEmpty) return;
    final port = int.tryParse(portCtrl.text.trim()) ?? 22;
    final login = loginCtrl.text.trim().isEmpty ? 'root' : loginCtrl.text.trim();
    final duration = int.tryParse(durationCtrl.text.trim()) ?? 0;

    try {
      await android.invokeMethod<void>('saveServerGroup', {
        'id': editingId,
        'name': name,
        'host': host,
        'port': port,
        'login': login,
        'duration': duration,
        'active': true,
      });
      if (mounted) {
        _cancelForm();
        await loadServers();
      }
    } on PlatformException catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message ?? 'Ошибка сохранения')),
        );
    }
  }

  Future<void> _deleteGroup(String id) async {
    try {
      await android.invokeMethod<void>('deleteServerGroup', {'id': id});
      if (mounted) await loadServers();
    } on PlatformException catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message ?? 'Ошибка удаления')),
        );
    }
  }

  Future<void> _selectGroup(String id) async {
    try {
      await android.invokeMethod<void>('selectServerGroup', {'id': id});
      if (mounted) await loadServers();
    } on PlatformException catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message ?? 'Ошибка выбора')),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = CsqttColors.of(context);
    return Column(
      children: [
        // Top bar: server selection + panel button
        CsqttPanel(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: activeGroupId,
                      items: groups
                          .where((g) => g['active'] == true)
                          .map((g) => DropdownMenuItem(
                            value: g['id'] as String?,
                            child: Text(
                              g['name'] as String? ?? 'Без имени',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ))
                          .toList(),
                      onChanged: (id) {
                        if (id != null) _selectGroup(id);
                      },
                      decoration: const InputDecoration(
                        labelText: 'Активный сервер',
                        border: OutlineInputBorder(borderSide: BorderSide.none),
                        filled: true,
                        fillColor: Colors.transparent,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                  FrostButton(
                    height: 40,
                    radius: 12,
                    onTap: () => action('native', {'destination': 'deploy'}),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.dashboard, size: 18),
                        SizedBox(width: 6),
                        Text('Панель'),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Groups list
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(error!),
                      const SizedBox(height: 12),
                      FrostButton(
                        height: 40,
                        radius: 12,
                        onTap: loadServers,
                        child: const Text('Повторить'),
                      ),
                    ],
                  ),
                )
              : groups.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Нет серверов',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      const Text('Добавьте первый сервер',
                          style: TextStyle(fontSize: 14, color: Colors.grey)),
                      const SizedBox(height: 24),
                      FrostButton(
                        height: 44,
                        radius: 14,
                        color: colors.accent,
                        onTap: () => setState(() => showForm = true),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.add, size: 20),
                            SizedBox(width: 8),
                            Text('Добавить сервер'),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  itemCount: groups.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final g = groups[i];
                    final isActive = g['active'] == true;
                    return CsqttPanel(
                      radius: 12,
                      padding: const EdgeInsets.all(14),
                      onTap: () => _selectGroup(g['id'] as String),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            spacing: 10,
                            children: [
                              Expanded(
                                child: Text(
                                  g['name'] as String? ?? 'Без имени',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (isActive)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: colors.accent.withValues(alpha: .2),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text(
                                    'АКТИВНЫЙ',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.green,
                                    ),
                                  ),
                                ),
                              IconButton(
                                icon: const Icon(Icons.edit, size: 18),
                                onPressed: () => _startEdit(id: g['id'] as String, g: g),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 18),
                                onPressed: () => _deleteGroup(g['id'] as String),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            spacing: 16,
                            children: [
                              _infoChip(context, '${g['host']}:${g['port']}'),
                              _infoChip(context, g['login'] as String? ?? 'root'),
                              _infoChip(
                                context,
                                (g['duration'] as int? ?? 0) == 0
                                    ? 'Бессрочно'
                                    : '${g['duration']} ч',
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
        // Add/Edit form
        if (showForm)
          Padding(
            padding: const EdgeInsets.all(16),
            child: CsqttPanel(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    editingId == null ? 'Новый сервер' : 'Редактировать сервер',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Имя сервера',
                      border: OutlineInputBorder(
                        borderSide: BorderSide.none,
                      ),
                      filled: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: hostCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Хост',
                            border: OutlineInputBorder(
                              borderSide: BorderSide.none,
                            ),
                            filled: true,
                          ),
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: portCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Порт',
                            border: OutlineInputBorder(
                              borderSide: BorderSide.none,
                            ),
                            filled: true,
                          ),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: loginCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Логин',
                            border: OutlineInputBorder(
                              borderSide: BorderSide.none,
                            ),
                            filled: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: durationCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Длительность (ч, 0 = бессрочно)',
                            border: OutlineInputBorder(
                              borderSide: BorderSide.none,
                            ),
                            filled: true,
                          ),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: 10),
                      FrostButton(
                        height: 48,
                        radius: 12,
                        color: colors.accent,
                        onTap: _saveGroup,
                        child: const Text('Сохранить',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            )),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  FrostButton(
                    height: 40,
                    radius: 12,
                    onTap: _cancelForm,
                    child: const Text('Отмена'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _infoChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: .3),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(text, style: const TextStyle(fontSize: 12)),
    );
  }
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
