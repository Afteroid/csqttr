import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'components.dart';
import 'glass.dart';
import 'palette.dart';

const _android = MethodChannel('csqtt/android');
typedef _Data = Map<Object?, Object?>;

Future<_Data> _fetch(String method, [Map<String, Object?>? arguments]) async =>
    await _android.invokeMapMethod<Object?, Object?>(method, arguments) ?? {};

Future<void> showCommunityLinks(BuildContext context) => glassDialog<void>(
  context,
  (dialog) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    children: [
      const Text('Доп. ссылки', style: v2Heading),
      for (final (label, key) in [
        ('Бесплатные конфиги', 'configs'),
        ('WDTT & CSQTT community', 'community'),
      ])
        ListTile(
          title: Text(label),
          trailing: const Icon(Icons.open_in_new),
          onTap: () async {
            try {
              await _android.invokeMethod<void>('communityLink', {'link': key});
            } on PlatformException {
              if (dialog.mounted)
                ScaffoldMessenger.of(dialog).showSnackBar(
                  const SnackBar(content: Text('Не удалось открыть ссылку')),
                );
            }
          },
        ),
    ],
  ),
);

Future<void> showTurnSettings(BuildContext context) =>
    _sheet<void>(context, 'TURN подсети', const _TurnSettings());

Future<void> showCustomTurnSettings(BuildContext context) =>
    _sheet<void>(context, 'Custom TURN IPs', const _CustomTurnSettings());

Future<bool?> showSubscription(BuildContext context) =>
    _sheet<bool>(context, 'Импорт подписки', const _Subscription());

Future<void> showResourceMeasurement(BuildContext context) =>
    _sheet<void>(context, 'Замер ресурсов', const _Measurement());

Future<bool?> showServerForm(BuildContext context) =>
    _sheet<bool>(context, 'Добавить сервер', const _ServerForm());

Future<T?> _sheet<T>(BuildContext context, String title, Widget body) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black38,
      builder: (context) {
        final colors = CsqttColors.of(context);
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Glass(
            color: colors.bottomSurface,
            radius: 24,
            grouped: false,
            sigma: 22,
            pauseBlurDuringTransition: true,
            child: BackdropGroup(
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      Center(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.textMuted.withValues(alpha: .5),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const SizedBox(width: 36, height: 4),
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(child: Text(title, style: v2Heading)),
                          GlassIconButton(
                            tooltip: 'Закрыть',
                            blur: false,
                            onTap: () => Navigator.pop(context),
                            child: const Icon(Icons.close),
                          ),
                        ],
                      ),
                      body,
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

class _TurnSettings extends StatefulWidget {
  const _TurnSettings();
  @override
  State<_TurnSettings> createState() => _TurnSettingsState();
}

class _TurnSettingsState extends State<_TurnSettings> {
  late final data = _fetch('turn');
  String? selected;
  String? limit;
  String? error;
  final latencies = <String, int?>{};
  bool testing = false;

  Future<void> checkLatency(Iterable<String> ids) async {
    setState(() {
      testing = true;
      latencies.clear();
      error = null;
    });
    try {
      for (final id in ids) {
        final ms = await _android.invokeMethod<int>('turnPing', {'id': id});
        if (!mounted) return;
        setState(() => latencies[id] = ms);
      }
    } on PlatformException catch (problem) {
      if (mounted)
        setState(() => error = problem.message ?? 'Не удалось проверить пинг');
    } finally {
      if (mounted) setState(() => testing = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_Data>(
    future: data,
    builder: (context, result) {
      final rules = result.data;
      if (result.hasError) return const Text('Не удалось загрузить подсети');
      if (rules == null)
        return const Center(child: CircularProgressIndicator());
      final current = selected ?? rules['selected'] as String? ?? '';
      final quota = limit ?? rules['limit'] as String? ?? 'ALL';
      final rows = (rules['subnets'] as List? ?? const []).cast<Map>();
      final minimum = int.tryParse(quota) ?? 0;
      return Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .43,
            ),
            child: RadioGroup<String>(
              groupValue: current,
              onChanged: (value) => setState(() => selected = value),
              child: ListView(
                shrinkWrap: true,
                children: [
                  const RadioListTile<String>(
                    value: '',
                    title: Text('Автоматически'),
                  ),
                  for (final subnet in rows)
                    RadioListTile<String>(
                      value: subnet['id'] as String,
                      enabled: (subnet['count'] as int) >= minimum,
                      title: Text(subnet['title'] as String),
                      subtitle: Text('${subnet['count']} IP'),
                      secondary: latencies.containsKey(subnet['id'])
                          ? Text(
                              latencies[subnet['id']] == null
                                  ? 'Нет ответа'
                                  : '${latencies[subnet['id']]} мс',
                            )
                          : null,
                    ),
                ],
              ),
            ),
          ),
          CsqttPanel(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(
              children: [
                const Expanded(child: Text('Количество используемых IP')),
                DropdownButton<String>(
                  value: quota,
                  items: [
                    for (final value in ['ALL', '1', '2', '4', '9'])
                      DropdownMenuItem(
                        value: value,
                        child: Text(value == 'ALL' ? 'Все' : value),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    limit = value;
                    final min = int.tryParse(value ?? '') ?? 0;
                    if (current.isNotEmpty &&
                        !rows.any(
                          (row) =>
                              row['id'] == current &&
                              (row['count'] as int) >= min,
                        )) {
                      selected = '';
                    }
                  }),
                ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: testing
                ? null
                : () => checkLatency(
                    rows
                        .where((row) => (row['count'] as int) >= minimum)
                        .map((row) => row['id'] as String),
                  ),
            child: Text(testing ? 'Проверяем пинг…' : 'Проверить пинг'),
          ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          _primary(context, 'Сохранить', () async {
            try {
              await _android.invokeMethod<void>('saveTurn', {
                'limit': quota,
                'selected': current,
              });
              if (context.mounted) Navigator.pop(context);
            } on PlatformException catch (problem) {
              if (mounted)
                setState(
                  () =>
                      error = problem.message ?? 'Не удалось сохранить подсеть',
                );
            }
          }),
        ],
      );
    },
  );
}

class _Subscription extends StatefulWidget {
  const _Subscription();
  @override
  State<_Subscription> createState() => _SubscriptionState();
}

class _SubscriptionState extends State<_Subscription> {
  final url = TextEditingController();
  _Data? preview;
  String? error;
  bool busy = false;

  @override
  void dispose() {
    url.dispose();
    super.dispose();
  }

  Future<void> run(bool importing) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final arguments = {'url': url.text.trim()};
      if (importing) {
        final message = await _android.invokeMethod<String>(
          'subscriptionImport',
          arguments,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message ?? 'Подписка добавлена')),
        );
        Navigator.pop(context, true);
      } else {
        final result = await _fetch('subscriptionPreview', arguments);
        if (mounted) setState(() => preview = result);
      }
    } on PlatformException catch (problem) {
      if (mounted)
        setState(
          () => error = problem.message ?? 'Не удалось открыть подписку',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final nodes = preview?['nodes'] as List? ?? const [];
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: url,
          enabled: !busy,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            hintText: 'https://…',
            labelText: 'Ссылка подписки',
          ),
          onChanged: (_) => setState(() {
            preview = null;
            error = null;
          }),
        ),
        if (preview != null) ...[
          Text('${preview?['title']} · Узлы: ${nodes.length}', style: v2Label),
          if (nodes.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: nodes.length,
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: CsqttPanel(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.dns_outlined),
                      title: Text(nodes[i].toString()),
                    ),
                  ),
                ),
              ),
            ),
        ],
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        _primary(
          context,
          busy
              ? 'Загрузка…'
              : preview == null
              ? 'Загрузить'
              : 'Импортировать',
          busy || url.text.trim().isEmpty ? null : () => run(preview != null),
        ),
      ],
    );
  }
}

class _Measurement extends StatefulWidget {
  const _Measurement();
  @override
  State<_Measurement> createState() => _MeasurementState();
}

class _MeasurementState extends State<_Measurement> {
  Timer? ticker;
  _Data current = {};
  bool unavailable = false;

  @override
  void initState() {
    super.initState();
    unawaited(update());
    ticker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(update()),
    );
  }

  @override
  void dispose() {
    ticker?.cancel();
    super.dispose();
  }

  Future<void> update() async {
    try {
      final snapshot = await _fetch('resource');
      if (mounted)
        setState(() {
          current = snapshot;
          unavailable = false;
        });
    } on PlatformException {
      if (mounted) setState(() => unavailable = true);
    }
  }

  Future<void> control(String mode) async {
    await _android.invokeMethod<void>('resourceControl', {'mode': mode});
    await update();
  }

  @override
  Widget build(BuildContext context) {
    String value(String key) =>
        (current[key] as num?)?.toStringAsFixed(1) ?? '—';
    final active = current['active'] == true;
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (unavailable) const Text('Замер недоступен'),
        CsqttPanel(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(
                active
                    ? 'Замер идёт · ${current['elapsed'] ?? 0} с'
                    : 'Текущая нагрузка',
                style: v2Label,
              ),
              Text('CPU ${value('cpu')}%  ·  Память ${value('ram')} МБ'),
              Text('↓ ${value('rx')} КБ/с   ↑ ${value('tx')} КБ/с'),
              Text('Активные потоки: ${current['workers'] ?? 0}'),
              if (current['elapsed'] != null &&
                  (current['elapsed'] as num) > 0) ...[
                Text(
                  'Пик CPU ${value('peakCpu')}% · Пик памяти ${value('peakRam')} МБ',
                ),
                Text(
                  'Передано: ${((current['bytes'] as num? ?? 0) / 1048576).toStringAsFixed(2)} МБ',
                ),
              ],
            ],
          ),
        ),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: _primary(
                context,
                active ? 'Остановить' : 'Начать замер',
                unavailable ? null : () => control(active ? 'stop' : 'start'),
              ),
            ),
            TextButton(
              onPressed: unavailable ? null : () => control('reset'),
              child: const Text('Сбросить'),
            ),
          ],
        ),
      ],
    );
  }
}

Future<bool?> showConnectionForm(
  BuildContext context,
  _Data defaults, {
  required bool add,
}) => _sheet<bool>(
  context,
  add ? 'Новый профиль' : 'Редактирование профиля',
  _ConnectionForm(defaults: defaults, add: add),
);

class _ConnectionForm extends StatefulWidget {
  const _ConnectionForm({required this.defaults, required this.add});

  final _Data defaults;
  final bool add;

  @override
  State<_ConnectionForm> createState() => _ConnectionFormState();
}

class _ConnectionFormState extends State<_ConnectionForm> {
  late final values = <String, String>{
    for (final key in ['name', 'host', 'port', 'password'])
      key: widget.defaults[key]?.toString() ?? '',
  };
  late int workers = (widget.defaults['workers'] as int? ?? 10).clamp(
    10,
    maximum,
  );
  int get maximum => widget.defaults['workersMax'] as int? ?? 100;
  bool visible = false;
  bool busy = false;
  String? error;

  Widget field(String key, String label, {TextInputType? type}) =>
      TextFormField(
        initialValue: values[key],
        enabled: !busy,
        keyboardType: type,
        obscureText: key == 'password' && !visible,
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: key == 'password'
              ? IconButton(
                  tooltip: visible ? 'Скрыть пароль' : 'Показать пароль',
                  icon: Icon(
                    visible
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: () => setState(() => visible = !visible),
                )
              : null,
        ),
        onChanged: (value) => values[key] = value,
      );

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await _android.invokeMethod<void>('saveProfile', {
        ...values,
        'add': widget.add,
        'workers': workers.toString(),
      });
      if (mounted) Navigator.pop(context, true);
    } on PlatformException catch (problem) {
      if (mounted)
        setState(
          () => error = problem.message ?? 'Не удалось сохранить профиль',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: 12,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      field('name', 'Имя профиля'),
      Row(
        spacing: 8,
        children: [
          Expanded(
            child: field('host', 'IP или домен', type: TextInputType.url),
          ),
          SizedBox(
            width: 86,
            child: field('port', 'Порт', type: TextInputType.number),
          ),
        ],
      ),
      field('password', 'Пароль подключения'),
      CsqttPanel(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [const Text('Потоки'), Text('$workers')],
            ),
            Slider(
              value: workers.toDouble(),
              min: 10,
              max: maximum.toDouble(),
              divisions: maximum > 10 ? (maximum - 10) ~/ 10 : null,
              label: '$workers',
              onChanged: busy || maximum == 10
                  ? null
                  : (value) => setState(() => workers = value.round()),
            ),
          ],
        ),
      ),
      if (error != null)
        Text(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      Row(
        spacing: 8,
        children: [
          Expanded(
            child: TextButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: const Text('Отмена'),
            ),
          ),
          Expanded(child: _primary(context, 'Сохранить', busy ? null : save)),
        ],
      ),
    ],
  );
}

class _ServerForm extends StatefulWidget {
  const _ServerForm();
  @override
  State<_ServerForm> createState() => _ServerFormState();
}

class _ServerFormState extends State<_ServerForm> {
  final values = <String, Object?>{'keys': false};
  bool visible = false;
  bool busy = false;
  String? error;

  Widget field(
    String key,
    String hint, {
    TextInputType? type,
    bool secret = false,
    int lines = 1,
  }) => TextFormField(
    key: ValueKey(key),
    initialValue: values[key] as String?,
    maxLines: lines,
    enabled: !busy,
    obscureText: secret && !visible,
    keyboardType: type,
    decoration: InputDecoration(
      hintText: hint,
      suffixIcon: secret
          ? IconButton(
              tooltip: visible ? 'Скрыть пароль' : 'Показать пароль',
              icon: Icon(
                visible
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
              onPressed: () => setState(() => visible = !visible),
            )
          : null,
    ),
    onChanged: (value) => setState(() => values[key] = value),
  );

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await _android.invokeMethod<void>('saveServer', values);
      if (mounted) Navigator.pop(context, true);
    } on PlatformException catch (problem) {
      if (mounted)
        setState(
          () => error = problem.message ?? 'Не удалось сохранить сервер',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keys = values['keys'] == true;
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field('name', 'Название сервера'),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: field(
                'host',
                'IP-адрес или домен',
                type: TextInputType.url,
              ),
            ),
            Expanded(child: field('login', 'Логин (root)')),
          ],
        ),
        if (keys) ...[
          field(
            'privateKey',
            'Приватный ключ SSH',
            type: TextInputType.multiline,
            lines: 3,
          ),
          field('passphrase', 'Пароль ключа SSH', secret: true),
        ] else
          field('password', 'Пароль SSH', secret: true),
        CsqttPanel(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            children: [
              const Expanded(child: Text('SSH ключи вместо пароля')),
              CsqttSwitch(
                label: 'SSH ключи вместо пароля',
                value: keys,
                onChanged: busy
                    ? null
                    : (value) => setState(() => values['keys'] = value),
              ),
            ],
          ),
        ),
        field('port', 'SSH порт 22', type: TextInputType.number),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        _primary(
          context,
          'Сохранить',
          busy || (values['host'] as String? ?? '').trim().isEmpty
              ? null
              : save,
        ),
      ],
    );
  }
}

Widget _primary(BuildContext context, String title, VoidCallback? callback) {
  final colors = CsqttColors.of(context);
  return FrostButton(
    height: 52,
    blur: false,
    color: colors.contrast,
    onTap: callback,
    child: Text(
      title,
      style: v2Label.copyWith(
        color: colors.onContrast,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _CustomTurnSettings extends StatefulWidget {
  const _CustomTurnSettings();
  @override
  State<_CustomTurnSettings> createState() => _CustomTurnSettingsState();
}

class _CustomTurnSettingsState extends State<_CustomTurnSettings> {
  final controller = TextEditingController();
  String? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await _fetch('settings');
      if (mounted) {
        controller.text = result['customTurnIps']?.toString() ?? '';
      }
    } on PlatformException {
      // ignore
    }
  }

  Future<void> _save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await _android.invokeMethod<void>('saveCustomTurnIps', {
        'ips': controller.text.trim(),
      });
      if (mounted) Navigator.pop(context);
    } on PlatformException catch (e) {
      setState(() => error = e.message ?? 'Не удалось сохранить');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        TextField(
          controller: controller,
          enabled: !busy,
          maxLines: 5,
          minLines: 3,
          decoration: const InputDecoration(
            labelText: 'Custom TURN IPs',
            hintText: '1.2.3.4:3478, 5.6.7.8:3478\nили по одному на строке',
            alignLabelWithHint: true,
          ),
        ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        _primary(
          context,
          busy ? 'Сохранение…' : 'Сохранить',
          busy ? null : _save,
        ),
      ],
    );
  }
}

Future<void> showMaxBinding(BuildContext context) =>
    _sheet<void>(context, 'Привязка MAX', const _MaxBinding());

class _MaxBinding extends StatefulWidget {
  const _MaxBinding();
  @override
  State<_MaxBinding> createState() => _MaxBindingState();
}

class _MaxBindingState extends State<_MaxBinding> {
  String? groupUrl;
  bool busy = false;
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await _fetch('maxBinding');
      if (mounted) {
        setState(() {
          groupUrl = result['groupUrl']?.toString();
          loaded = true;
        });
      }
    } on PlatformException {
      if (mounted) setState(() => loaded = true);
    }
  }

  Future<void> _bind() async {
    setState(() => busy = true);
    try {
      await _android.invokeMethod<String>('maxBind');
      await _load();
    } on PlatformException catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message ?? 'Ошибка')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _unbind() async {
    setState(() => busy = true);
    try {
      await _android.invokeMethod<void>('maxUnbind');
      _load();
    } on PlatformException catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message ?? 'Ошибка')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!loaded) return const Center(child: CircularProgressIndicator());
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(
          groupUrl ?? 'Группа не выбрана',
          style: Theme.of(context).textTheme.bodySmall,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            OutlinedButton.icon(
              onPressed: busy ? null : _bind,
              icon: const Icon(Icons.link, size: 18),
              label: Text(groupUrl != null ? 'Изменить привязку' : 'Привязать'),
            ),
            if (groupUrl != null)
              TextButton(
                onPressed: busy ? null : _unbind,
                child: const Text('Отвязать'),
              ),
          ],
        ),
        if (busy) ...[
          const SizedBox(height: 8),
          const LinearProgressIndicator(),
        ],
      ],
    );
  }
}

Future<void> showConfigTransfer(
  BuildContext context, {
  bool routingOnly = false,
}) => _sheet<void>(
  context,
  'Импорт и экспорт',
  _ConfigTransfer(routingOnly: routingOnly),
);

class _ConfigTransfer extends StatefulWidget {
  const _ConfigTransfer({required this.routingOnly});
  final bool routingOnly;

  @override
  State<_ConfigTransfer> createState() => _ConfigTransferState();
}

class _ConfigTransferState extends State<_ConfigTransfer> {
  bool busy = false;
  String? status;

  Future<void> transfer(bool importing) async {
    setState(() {
      busy = true;
      status = null;
    });
    try {
      final args = <String, Object?>{'routingOnly': widget.routingOnly};
      if (importing) {
        final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
        args['json'] = clipboard?.text ?? '';
        await _android.invokeMethod<bool>('importConfig', args);
      } else {
        final json = await _android.invokeMethod<String>('exportConfig', args);
        if (json != null) await Clipboard.setData(ClipboardData(text: json));
      }
      if (mounted)
        setState(
          () => status = importing
              ? 'Настройки импортированы'
              : 'Настройки скопированы',
        );
    } on PlatformException catch (error) {
      if (mounted) setState(() => status = error.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      ListTile(
        title: const Text('Скопировать настройки'),
        enabled: !busy,
        onTap: busy ? null : () => transfer(false),
      ),
      ListTile(
        title: const Text('Импортировать из буфера обмена'),
        enabled: !busy,
        onTap: busy ? null : () => transfer(true),
      ),
      if (status != null) Text(status!),
    ],
  );
}

Future<void> showDeployActions(BuildContext context) =>
    _sheet<void>(context, 'Управление сервером', const _DeployActions());

class _DeployActions extends StatefulWidget {
  const _DeployActions();

  @override
  State<_DeployActions> createState() => _DeployActionsState();
}

class _DeployActionsState extends State<_DeployActions> {
  String? status;
  bool busy = false;

  Future<void> run(String operation) async {
    if (operation == 'install') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Установить или обновить CSQTTR?'),
          content: const Text(
            'Приложение проверит текущую установку на выбранном сервере.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Продолжить'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }
    setState(() {
      busy = true;
      status = null;
    });
    try {
      final result = await _android.invokeMethod<String>('deployAction', {
        'operation': operation,
      });
      if (mounted) setState(() => status = result);
    } on PlatformException catch (error) {
      if (mounted) setState(() => status = error.message ?? 'Ошибка SSH');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      ListTile(
        title: const Text('Проверить сервер'),
        enabled: !busy,
        onTap: busy ? null : () => run('check'),
      ),
      ListTile(
        title: const Text('Установить или обновить'),
        enabled: !busy,
        onTap: busy ? null : () => run('install'),
      ),
      if (busy) const LinearProgressIndicator(),
      if (status != null) Text(status!),
    ],
  );
}

Future<void> showVkAccounts(BuildContext context) =>
    _sheet<void>(context, 'Аккаунты VK', const _VkAccounts());

class _VkAccounts extends StatefulWidget {
  const _VkAccounts();

  @override
  State<_VkAccounts> createState() => _VkAccountsState();
}

class _VkAccountsState extends State<_VkAccounts> {
  late Future<_Data> accounts = _fetch('vkAccounts');
  bool busy = false;
  String? error;

  Future<void> run(String method, [Map<String, Object?>? arguments]) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await _android.invokeMethod<void>(method, arguments);
      if (mounted) setState(() => accounts = _fetch('vkAccounts'));
    } on PlatformException catch (failure) {
      if (mounted) setState(() => error = failure.message ?? 'Ошибка VK');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_Data>(
    future: accounts,
    builder: (context, result) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (result.hasError) const Text('Не удалось загрузить аккаунты'),
        for (final id in (result.data?['ids'] as List<Object?>? ?? const []))
          ListTile(
            title: Text('VK $id'),
            onTap: busy ? null : () => run('vkSelectAccount', {'id': id}),
            trailing: IconButton(
              tooltip: 'Удалить аккаунт',
              onPressed: busy ? null : () => run('vkRemoveAccount', {'id': id}),
              icon: const Icon(Icons.logout),
            ),
          ),
        ListTile(
          title: const Text('Войти в VK'),
          onTap: busy ? null : () => run('vkLogin', {'choose': true}),
        ),
        if (busy) const LinearProgressIndicator(),
        if (error != null) Text(error!),
      ],
    ),
  );
}
