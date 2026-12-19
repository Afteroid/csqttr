import 'features.dart' show showConfigTransfer;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'components.dart';
import 'glass.dart';
import 'palette.dart';

const _android = MethodChannel('csqtt/android');

enum _RuleType {
  apps('app', 'APP', 'Маршрутизация приложений', 'прил.'),
  ips('ip', 'IP', 'Маршрутизация по ip', 'ip'),
  domains('domain', 'DM', 'Маршрутизация по доменам', 'доменов');

  const _RuleType(this.key, this.badge, this.title, this.unit);
  final String key;
  final String badge;
  final String title;
  final String unit;
}

Iterable<String> _items(String? raw) =>
    (raw ?? '').split(RegExp(r'[,;\s]+')).where((rule) => rule.isNotEmpty);

class RoutingScreen extends StatefulWidget {
  const RoutingScreen({super.key});
  @override
  State<RoutingScreen> createState() => _RoutingScreenState();
}

class _RoutingScreenState extends State<RoutingScreen> {
  late Future<Map<Object?, Object?>?> rules = _android.invokeMapMethod(
    'routing',
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<Object?, Object?>?>(
    future: rules,
    builder: (context, result) {
      final colors = CsqttColors.of(context);
      if (result.hasError)
        return const Center(child: Text('Не удалось прочитать правила'));
      final data = result.data;
      if (data == null) return const Center(child: CircularProgressIndicator());
      return ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          if (data['server'] == true)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Правила IP и доменов заданы сервером.'),
            ),
          for (final type in _RuleType.values)
            if (data['server'] != true || type == _RuleType.apps)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: CsqttPanel(
                  padding: const EdgeInsets.all(12),
                  onTap: () => edit(type, data),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Row(
                        spacing: 12,
                        children: [
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.contrast,
                              shape: BoxShape.circle,
                            ),
                            child: SizedBox.square(
                              dimension: 42,
                              child: Center(
                                child: Text(
                                  type.badge,
                                  style: TextStyle(
                                    color: colors.onContrast,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              type.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 18,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Icon(
                            Icons.chevron_right,
                            size: 20,
                            color: colors.textSecondary,
                          ),
                        ],
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius: BorderRadius.circular(26),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          child: Text(
                            _countLabel(data, type),
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontWeight: FontWeight.w600,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          CsqttPanel(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            onTap: () async {
              await showConfigTransfer(context, routingOnly: true);
              if (mounted) _refreshRules();
            },
            child: SizedBox(
              height: 64,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Импорт и экспорт правил', style: v2Label),
                        Text(
                          'Резервное копирование и перенос настроек',
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );

  String _countLabel(Map<Object?, Object?> data, _RuleType type) {
    final prefix = type.key;
    final list = data['${prefix}White'] == true ? 'White' : 'Black';
    final count = _items(data['$prefix${list}List'] as String?).length;
    if (type == _RuleType.domains &&
        list == 'Black' &&
        data['templates'] == true) {
      return 'Шаблон: ${data['templateCount'] ?? 0} доменов';
    }
    return 'Настроено $count ${type.unit}';
  }

  void _refreshRules() {
    final updated = _android.invokeMapMethod<Object?, Object?>('routing');
    setState(() {
      rules = updated;
    });
  }

  Future<void> edit(_RuleType type, Map<Object?, Object?> data) async {
    final result = await showModalBottomSheet<Map<String, Object>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (context) => _RulesSheet(type: type, data: data),
    );
    if (result == null || !mounted) return;
    try {
      await _android.invokeMethod<void>('saveRouting', result);
      if (mounted) _refreshRules();
    } on PlatformException catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.message ?? 'Не удалось сохранить правила'),
          ),
        );
    }
  }
}

class _RulesSheet extends StatefulWidget {
  const _RulesSheet({required this.type, required this.data});
  final _RuleType type;
  final Map<Object?, Object?> data;
  @override
  State<_RulesSheet> createState() => _RulesSheetState();
}

class _RulesSheetState extends State<_RulesSheet> {
  late bool white;
  late bool templates;
  late Set<String> blackApps;
  late Set<String> whiteApps;
  late final TextEditingController blackRules;
  late final TextEditingController whiteRules;
  late final Future<List<dynamic>?> apps;
  String query = '';
  Future<int?>? recognized;

  @override
  void initState() {
    super.initState();
    final prefix = widget.type.key;
    white =
        widget.data['server'] != true && widget.data['${prefix}White'] == true;
    templates = widget.data['templates'] == true;
    blackApps = _items(widget.data['${prefix}BlackList'] as String?).toSet();
    whiteApps = _items(widget.data['${prefix}WhiteList'] as String?).toSet();
    blackRules = TextEditingController(text: blackApps.join('\n'));
    whiteRules = TextEditingController(text: whiteApps.join('\n'));
    apps = widget.type == _RuleType.apps
        ? _android.invokeListMethod('apps')
        : Future.value(const []);
    if (widget.type != _RuleType.apps) _countRules();
  }

  @override
  void dispose() {
    blackRules.dispose();
    whiteRules.dispose();
    super.dispose();
  }

  void _countRules() {
    recognized = _android.invokeMethod<int>('ruleCount', {
      'kind': widget.type.key,
      'text': (white ? whiteRules : blackRules).text,
    });
  }

  void save() {
    final isApps = widget.type == _RuleType.apps;
    Navigator.pop(context, {
      'kind': widget.type.key,
      'white': white,
      'templates': templates,
      'blackList': isApps
          ? blackApps.join(',')
          : _items(blackRules.text).join(','),
      'whiteList': isApps
          ? whiteApps.join(',')
          : _items(whiteRules.text).join(','),
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = CsqttColors.of(context);
    return FractionallySizedBox(
      heightFactor: .965,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: _RulesSurface(
          child: BackdropGroup(
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    const SizedBox(height: 10),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.textMuted.withValues(alpha: .5),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const SizedBox(width: 36, height: 4),
                    ),
                    SizedBox(
                      height: 56,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.type.title,
                              style: v2Label.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          GlassIconButton(
                            tooltip: 'Закрыть',
                            blur: false,
                            onTap: save,
                            child: const Icon(Icons.close, size: 24),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      spacing: 8,
                      children: [
                        for (final (label, mode) in [
                          ('Чёрный список', false),
                          ('Белый список', true),
                        ])
                          Expanded(
                            child: FrostButton(
                              height: 40,
                              blur: false,
                              color: mode == white
                                  ? colors.contrast
                                  : colors.bottomSurface,
                              onTap: () => setState(() {
                                white = mode;
                                if (widget.type != _RuleType.apps)
                                  _countRules();
                              }),
                              child: Text(
                                label,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: mode == white
                                      ? colors.onContrast
                                      : colors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: widget.type == _RuleType.apps
                          ? appList(colors)
                          : ruleList(),
                    ),
                    if (widget.type != _RuleType.apps)
                      Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 16),
                        child: Row(
                          children: [
                            Expanded(
                              child: FutureBuilder<int?>(
                                future: recognized,
                                builder: (context, result) => Text(
                                  'Распознано: ${result.data ?? 0}',
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            FrostButton(
                              height: 36,
                              blur: false,
                              onTap: save,
                              color: colors.contrast,
                              child: Text(
                                'Готово',
                                style: TextStyle(
                                  color: colors.onContrast,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                ),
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
        ),
      ),
    );
  }

  Widget appList(CsqttColors colors) {
    final selected = white ? whiteApps : blackApps;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          decoration: const InputDecoration(
            hintText: 'Поиск приложений',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (value) =>
              setState(() => query = value.toLowerCase().trim()),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            'Выбрано: ${selected.length} (${white ? 'включено' : 'исключено'})',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: colors.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<dynamic>?>(
            future: apps,
            builder: (context, result) {
              if (result.hasError)
                return const Center(
                  child: Text('Не удалось загрузить список приложений'),
                );
              if (result.data == null)
                return const Center(child: CircularProgressIndicator());
              final all = result.data!.cast<Map>();
              final values = all.where((item) {
                if (query.isEmpty)
                  return item['system'] == false ||
                      selected.contains(item['package']);
                return item['label'].toString().toLowerCase().contains(query) ||
                    item['package'].toString().toLowerCase().contains(query);
              }).toList();
              return ListView.builder(
                itemCount: values.length,
                itemBuilder: (context, index) {
                  final item = values[index];
                  final package = item['package'] as String;
                  final label = item['label'] as String;
                  return CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(label),
                    subtitle: Text(package),
                    value: selected.contains(package),
                    onChanged: (checked) => setState(() {
                      if (checked == true) {
                        selected.add(package);
                      } else {
                        selected.remove(package);
                      }
                    }),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget ruleList() => Column(
    children: [
      if (widget.type == _RuleType.domains)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Список доменов'),
          value: templates,
          onChanged: (value) => setState(() => templates = value),
        ),
      Expanded(
        child: TextField(
          controller: white ? whiteRules : blackRules,
          onChanged: (_) => setState(_countRules),
          expands: true,
          maxLines: null,
          keyboardType: TextInputType.multiline,
          textAlignVertical: TextAlignVertical.top,
          decoration: InputDecoration(
            hintText: widget.type == _RuleType.ips
                ? '1.2.3.4/32\n1.2.3.4\n1.2.3.4-1.2.3.255'
                : 'example.com',
          ),
        ),
      ),
    ],
  );
}

class _RulesSurface extends StatelessWidget {
  const _RulesSurface({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = CsqttColors.of(context);
    final reduce =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.highContrastOf(context);
    final background = reduce
        ? colors.bottomSurface
        : Color.alphaBlend(
            colors.bottomSurface.withValues(alpha: glassTintOpacity),
            Color.alphaBlend(Colors.black54, colors.background),
          );
    final animation = ModalRoute.of(context)?.animation;
    final blurredHeader = Glass(
      color: colors.bottomSurface,
      radius: 0,
      sigma: 12,
      grouped: false,
      child: const SizedBox.expand(),
    );
    final headerBackdrop = animation == null
        ? blurredHeader
        : AnimatedBuilder(
            animation: animation,
            child: blurredHeader,
            builder: (context, child) =>
                animation.isCompleted ? child! : ColoredBox(color: background),
          );
    // The form already covers the body. Only sample the backdrop behind the handle and controls.
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final header = constraints.maxHeight.clamp(0, 124).toDouble();
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                top: header,
                left: 0,
                right: 0,
                bottom: 0,
                child: ColoredBox(color: background),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: header,
                child: headerBackdrop,
              ),
              child,
            ],
          );
        },
      ),
    );
  }
}
