import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'components.dart';
import 'panel_api.dart';
import 'panel_peer.dart';

const _bridge = MethodChannel('csqtt/android');

class ServersScreen extends StatefulWidget {
  const ServersScreen({super.key, required this.onAdd, this.onManage});
  final VoidCallback onAdd;
  final VoidCallback? onManage;

  @override
  State<ServersScreen> createState() => _ServersScreenState();
}

class _ServersScreenState extends State<ServersScreen> {
  late Future<List<Map<String, dynamic>>> _servers = _load();
  late Future<Map<String, dynamic>?> _active = _bridge.invokeMapMethod(
    'server',
  );

  Future<List<Map<String, dynamic>>> _load() async {
    final result = await _bridge.invokeMapMethod<String, dynamic>(
      'panelServers',
    );
    return (result?['servers'] as List? ?? const [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  void _reload() => setState(() {
    _servers = _load();
    _active = _bridge.invokeMapMethod('server');
  });

  void _open(Map<String, dynamic> row) {
    final host = (row['host'] as String).trim();
    final bareHost = host.startsWith('[') && host.endsWith(']')
        ? host.substring(1, host.length - 1)
        : host;
    final path = (row['path'] as String? ?? '')
        .split('/')
        .where((s) => s.isNotEmpty)
        .toList();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PanelScreen(
          name: row['name'] as String? ?? host,
          address: Uri(
            scheme: 'https',
            host: bareHost,
            port: row['port'] as int? ?? 46002,
            pathSegments: path,
          ),
          username: row['user'] as String? ?? '',
        ),
      ),
    );
  }

  Future<void> _openAddress() async {
    final result = await _fields(context, 'Открыть панель', const [
      _Field('url', 'HTTPS-адрес панели', keyboard: TextInputType.url),
    ]);
    if (result == null || !mounted) return;
    final uri = Uri.tryParse(result['url']!.trim());
    if (!_isPanelUrl(uri)) {
      _snack(context, 'Укажите HTTPS-адрес панели без логина и параметров.');
      return;
    }
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PanelScreen(name: uri!.host, address: uri),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _servers,
    builder: (context, snap) {
      final ready = snap.connectionState == ConnectionState.done;
      final rows = snap.data ?? const <Map<String, dynamic>>[];
      final empty = ready && !snap.hasError && rows.isEmpty;
      return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _openAddress,
                        icon: const Icon(Icons.link),
                        label: const Text('Открыть панель по адресу'),
                      ),
                    ),
                    IconButton(
                      onPressed: _reload,
                      icon: const Icon(Icons.refresh),
                      tooltip: 'Обновить список',
                    ),
                  ],
                ),
                if (widget.onManage != null)
                  FutureBuilder(
                    future: _active,
                    builder: (context, snap) {
                      final active = snap.data;
                      final host = active?['host'] as String?;
                      if (host == null || host.isEmpty)
                        return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: CsqttPanel(
                          padding: EdgeInsets.zero,
                          child: ListTile(
                            leading: const Icon(Icons.dns_outlined),
                            title: Text(active?['name'] as String? ?? host),
                            subtitle: Text('Управление сервером · $host'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: widget.onManage,
                          ),
                        ),
                      );
                    },
                  ),

                const SizedBox(height: 12),
                if (empty && widget.onManage == null)
                  OutlinedButton.icon(
                    onPressed: widget.onAdd,
                    icon: const Icon(Icons.add),
                    label: const Text('Добавить сервер'),
                  ),
              ],
            ),
          ),
          if (!ready)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (snap.hasError)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Text(
                  'Не удалось прочитать список. Нажмите «Обновить список».',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else if (empty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 24,
                  ),
                  child: Text(
                    'Пусто…\nДобавьте свой сервер через плюсик.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 24),
              sliver: SliverList.list(
                children: [
                  for (final row in rows)
                    Card(
                      child: ListTile(
                        onTap: () => _open(row),
                        title: Text(row['name']?.toString() ?? 'Сервер'),
                        subtitle: Text('${row['host']}:${row['port']}'),
                        leading: const Icon(Icons.dns_outlined),
                        trailing: const Icon(Icons.chevron_right),
                      ),
                    ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

bool _isPanelUrl(Uri? uri) =>
    uri != null &&
    uri.scheme == 'https' &&
    uri.host.isNotEmpty &&
    uri.userInfo.isEmpty &&
    !uri.authority.contains('@') &&
    !uri.hasQuery &&
    !uri.hasFragment &&
    !uri.pathSegments.any(
      (s) => s == '.' || s == '..' || s.contains('/') || s.contains('\\'),
    );

class PanelScreen extends StatefulWidget {
  const PanelScreen({
    super.key,
    required this.name,
    required this.address,
    this.username = '',
  });
  final String name;
  final Uri address;
  final String username;

  @override
  State<PanelScreen> createState() => _PanelScreenState();
}

class _PanelScreenState extends State<PanelScreen> {
  final _form = GlobalKey<FormState>();
  late final _url = TextEditingController(text: widget.address.toString());
  late final _user = TextEditingController(text: widget.username);
  final _password = TextEditingController();
  final _pin = TextEditingController();
  PanelApi? _api;
  PanelPeerProxy? _proxy;
  List<PanelPeerConfig> _route = const [];
  bool _usePeer = false, _busy = false, _authorized = false;
  String? _error;
  List<Map<String, dynamic>> _clients = [], _groups = [];

  void _closeSession() {
    _api?.close();
    _api = null;
    _proxy?.close();
    _proxy = null;
    _authorized = false;
    _clients = [];
    _groups = [];
  }

  @override
  void dispose() {
    _closeSession();
    _password.clear();
    _password.dispose();
    _user.dispose();
    _url.dispose();
    _pin.dispose();
    super.dispose();
  }

  Uri? get _address => Uri.tryParse(_url.text.trim());

  Future<void> _browser() async {
    final uri = _address;
    if (!_isPanelUrl(uri)) {
      _snack(context, 'Проверьте HTTPS-адрес панели.');
      return;
    }
    try {
      await _bridge.invokeMethod<void>('openPanelBrowser', {
        'url': uri.toString(),
      });
    } on PlatformException {
      if (mounted) _snack(context, 'Не удалось открыть браузер.');
    }
  }

  Future<void> _peer(bool value) async {
    if (_busy) return;
    if (value) {
      final uri = _address;
      if (!_isPanelUrl(uri) || uri!.port != 443) {
        _snack(context, 'Укажите HTTPS-адрес панели, входящей в P2P-сеть.');
        return;
      }
      final raw = await _bridge.invokeMethod<String>('peerDirectory');
      if (!mounted || _busy) return;
      final data = raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
      final panels = data?['panels'] as Map<String, dynamic>? ?? const {};
      final panel = panels.entries
          .where((row) => row.value['host'] == uri.host)
          .firstOrNull;
      if (panel == null) {
        _snack(context, 'Эта панель пока недоступна через P2P.');
        return;
      }
      final nodes = data?['nodes'] as List? ?? const [];
      _route = [
        for (final node in nodes)
          PanelPeerConfig(
            brokerHost: node['host'] as String,
            brokerPort: node['port'] as int,
            certificate: node['certificate'] as String,
            alias: panel.key,
            token: panel.value['owner'] as String,
          ),
      ];
      if (_route.isEmpty) {
        _snack(context, 'Нет доступных P2P-координаторов.');
        return;
      }
    }
    setState(() {
      _closeSession();
      _usePeer = value;
      _error = null;
    });
  }

  Future<void> _run(Future<void> Function() work, {bool login = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } on PanelApiException catch (e) {
      if (!mounted) return;
      setState(() {
        if (login || e.statusCode == 401) _closeSession();
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (login) _closeSession();
        _error = _usePeer
            ? 'Не удалось подключиться через настроенный P2P-маршрут.'
            : 'Не удалось выполнить запрос к панели.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _login() async {
    if (_form.currentState?.validate() != true) return;
    await _run(() async {
      final uri = _address!;
      _closeSession();
      final user = _user.text;
      final pass = _password.text;
      final fingerprint = _pin.text.trim();
      if (_usePeer) {
        final proxy = PanelPeerProxy.pool(_route, uri);
        _proxy = proxy;
        await proxy.start();
        if (!mounted) {
          proxy.close();
          return;
        }
      }
      final api = PanelApi(
        uri,
        loopbackProxyPort: _proxy?.port,
        certificateFingerprint: fingerprint.isEmpty ? null : fingerprint,
      );
      _api = api;
      try {
        await api.login(user, pass);
        await _reload();
        if (mounted) setState(() => _authorized = true);
      } finally {
        if (mounted) _password.clear();
      }
    }, login: true);
  }

  Future<void> _reload() async {
    final api = _api!;
    final result = await Future.wait([api.clients(), api.groups()]);
    if (!mounted || _api != api) return;
    setState(() {
      _clients = result[0];
      _groups = result[1];
    });
  }

  Future<void> _logout() => _run(() async {
    try {
      await _api!.logout();
    } finally {
      if (mounted) setState(_closeSession);
    }
  });

  Future<void> _group([Map<String, dynamic>? row]) async {
    final form = await _fields(
      context,
      row == null ? 'Новая группа' : 'Переименовать группу',
      [_Field('name', 'Название', initial: row?['name']?.toString() ?? '')],
    );
    if (!mounted || form == null || _api == null) return;
    final name = form['name']!.trim();
    if (name.isEmpty || utf8.encode(name).length > 64) {
      _snack(context, 'Название группы должно занимать от 1 до 64 байт.');
      return;
    }
    await _mutate(
      (api) => row == null
          ? api.createGroup(name)
          : api.updateGroup(row['id'] as String, name),
    );
  }

  Future<void> _delete(
    String what,
    String warning,
    Future<void> Function(PanelApi) op,
  ) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(what),
        content: Text(warning),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (mounted && yes == true && _api != null) await _mutate(op);
  }

  Future<void> _mutate(Future<void> Function(PanelApi) op) => _run(() async {
    await op(_api!);
    if (mounted) await _reload();
  });

  Future<void> _client([Map<String, dynamic>? row]) async {
    final expires = (row?['expires'] as num?)?.toInt() ?? 0;
    final remaining = expires > 0
        ? ((expires - DateTime.now().millisecondsSinceEpoch ~/ 1000 + 86399) ~/
                  86400)
              .clamp(1, 3650)
        : 0;
    final byId = <String, String>{
      '': 'Без группы',
      for (final g in _groups) g['id'].toString(): g['name'].toString(),
    };
    final values = await _fields(
      context,
      row == null ? 'Создать конфиг' : 'Редактировать конфиг',
      [
        _Field('name', 'Имя', initial: row?['name']?.toString() ?? ''),
        _Field(
          'days',
          row == null
              ? 'Срок (дни, 0 = бессрочно)'
              : 'Новый срок (пусто = оставить)',
          keyboard: TextInputType.number,
          initial: row == null ? '0' : '',
          required: row == null,
        ),
        _Field(
          'workers',
          'Потоки (0 = по умолчанию)',
          keyboard: TextInputType.number,
          initial: row?['workers']?.toString() ?? '0',
        ),
        _Field(
          'group',
          'Группа',
          initial: row?['group_id']?.toString() ?? '',
          options: byId,
          required: false,
        ),
      ],
    );
    if (!mounted || values == null || _api == null) return;
    final daysInput = values['days']!.trim();
    final days = daysInput.isEmpty && row != null
        ? remaining
        : int.tryParse(daysInput);
    final workers = int.tryParse(values['workers']!.trim());
    final name = values['name']!.trim();
    if (name.isEmpty ||
        days == null ||
        days < 0 ||
        days > 3650 ||
        workers == null ||
        (workers != 0 && (workers < 3 || workers > 100))) {
      _snack(context, 'Проверьте имя, срок (0–3650) и потоки (0 или 3–100).');
      return;
    }
    final payload = <String, dynamic>{
      'name': name,
      'days': days,
      'workers': workers,
      'group_id': values['group'],
      if (row != null) ...{
        'hash': row['vk_hashes'] ?? row['vk_hash'] ?? '',
        'vk_token': row['vk_token'] == true,
        if ((row['peer_port'] as num?)?.toInt() case final int p when p > 0)
          'peer_port': p,
        if (row['local_port'] is num) 'local_port': row['local_port'],
        'preserve_expiry': daysInput.isEmpty,
      },
    };
    await _mutate(
      (api) => row == null
          ? api.createClient(payload)
          : api.updateClient(row['password'] as String, payload),
    );
  }

  Widget _body() => ListView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
    children: [
      SwitchListTile(
        title: const Text('Использовать P2P'),
        subtitle: Text(
          _usePeer
              ? 'Поиск первого доступного пира в сети'
              : 'Прямое HTTPS-подключение',
        ),
        value: _usePeer,
        onChanged: _busy ? null : _peer,
      ),
      if (_busy) const LinearProgressIndicator(),
      if (_error case final String error)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      if (!_authorized)
        Form(
          key: _form,
          child: Column(
            children: [
              TextFormField(
                controller: _url,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'HTTPS-адрес панели',
                ),
                validator: (_) =>
                    _isPanelUrl(_address) ? null : 'Проверьте HTTPS-адрес',
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _user,
                decoration: const InputDecoration(labelText: 'Логин панели'),
                validator: (s) =>
                    s == null || s.isEmpty ? 'Введите логин' : null,
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Пароль панели'),
                onFieldSubmitted: (_) => _busy ? null : _login(),
                validator: (s) =>
                    s == null || s.isEmpty ? 'Введите пароль' : null,
              ),
              ExpansionTile(
                title: const Text('Самоподписанный сертификат'),
                children: [
                  TextFormField(
                    controller: _pin,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      labelText: 'Проверенный SHA-256 (необязательно)',
                      helperText:
                          'Возьмите отпечаток из доверенной SSH-консоли, не из веб-страницы.',
                      helperMaxLines: 2,
                    ),
                    validator: (s) =>
                        (s ?? '').trim().isEmpty ||
                            RegExp(
                              r'^[0-9a-fA-F]{64}$',
                            ).hasMatch(s!.replaceAll(':', '').trim())
                        ? null
                        : 'Нужен SHA-256 сертификата.',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _busy ? null : _login,
                child: const Text('Войти'),
              ),
            ],
          ),
        )
      else ...[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonal(
              onPressed: _busy ? null : () => _client(),
              child: const Text('Создать конфиг'),
            ),
            FilledButton.tonal(
              onPressed: _busy ? null : () => _group(),
              child: const Text('Создать группу'),
            ),
            TextButton(
              onPressed: _busy ? null : () => _run(_reload),
              child: const Text('Обновить'),
            ),
            TextButton(
              onPressed: _busy ? null : _logout,
              child: const Text('Выйти'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Text('Группы', style: v2Heading),
        if (_groups.isEmpty) const ListTile(title: Text('Групп пока нет')),
        for (final g in _groups)
          Card(
            child: ListTile(
              title: Text(g['name']?.toString() ?? 'Группа'),
              subtitle: Text('Конфигов: ${g['member_count'] ?? 0}'),
              onTap: _busy ? null : () => _group(g),
              trailing: IconButton(
                tooltip: 'Удалить группу',
                onPressed: _busy
                    ? null
                    : () => _delete(
                        'Удалить группу?',
                        'Панель удалит и все конфиги в этой группе.',
                        (api) => api.deleteGroup(g['id'] as String),
                      ),
                icon: const Icon(Icons.delete_outline),
              ),
            ),
          ),
        const SizedBox(height: 12),
        const Text('Конфиги', style: v2Heading),
        if (_clients.isEmpty) const ListTile(title: Text('Конфигов пока нет')),
        for (final c in _clients)
          Card(
            child: ListTile(
              title: Text(c['name']?.toString() ?? 'Конфиг'),
              subtitle: Text(c['active'] == true ? 'Активен' : 'Отключён'),
              onTap: _busy ? null : () => _client(c),
              trailing: PopupMenuButton<String>(
                enabled: !_busy,
                onSelected: (action) async {
                  final key = c['password'] as String;
                  switch (action) {
                    case 'edit':
                      await _client(c);
                    case 'copy':
                      if (c['link'] case final String link
                          when link.isNotEmpty) {
                        await Clipboard.setData(ClipboardData(text: link));
                        if (mounted) _snack(context, 'Ссылка скопирована');
                      }
                    case 'toggle':
                      await _mutate((api) => api.toggleClient(key));
                    case 'delete':
                      await _delete(
                        'Удалить конфиг?',
                        'Эта ссылка перестанет работать.',
                        (api) => api.deleteClient(key),
                      );
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'edit',
                    child: Text('Редактировать'),
                  ),
                  if (c['link'] case final String link when link.isNotEmpty)
                    const PopupMenuItem(
                      value: 'copy',
                      child: Text('Скопировать ссылку'),
                    ),
                  PopupMenuItem(
                    value: 'toggle',
                    child: Text(c['active'] == true ? 'Отключить' : 'Включить'),
                  ),
                  const PopupMenuItem(value: 'delete', child: Text('Удалить')),
                ],
              ),
            ),
          ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.name),
      actions: [
        TextButton.icon(
          onPressed: _browser,
          icon: const Icon(Icons.open_in_browser),
          label: const Text('Панель'),
        ),
      ],
    ),
    body: SafeArea(child: _body()),
  );
}

void _snack(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

class _Field {
  const _Field(
    this.id,
    this.label, {
    this.initial = '',
    this.keyboard,
    this.secret = false,
    this.required = true,
    this.options,
  });
  final String id, label, initial;
  final TextInputType? keyboard;
  final bool secret, required;
  final Map<String, String>? options;
}

Future<Map<String, String>?> _fields(
  BuildContext context,
  String title,
  List<_Field> fields,
) async {
  final key = GlobalKey<FormState>();
  final values = {for (final field in fields) field.id: field.initial};
  return showDialog<Map<String, String>>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Form(
        key: key,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final f in fields)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: f.options == null
                      ? TextFormField(
                          initialValue: f.initial,
                          obscureText: f.secret,
                          keyboardType: f.keyboard,
                          decoration: InputDecoration(labelText: f.label),
                          validator: (s) =>
                              f.required && (s ?? '').trim().isEmpty
                              ? 'Обязательное поле'
                              : null,
                          onSaved: (s) => values[f.id] = s ?? '',
                        )
                      : DropdownButtonFormField<String>(
                          initialValue: f.options!.containsKey(f.initial)
                              ? f.initial
                              : '',
                          isExpanded: true,
                          decoration: InputDecoration(labelText: f.label),
                          onChanged: (s) => values[f.id] = s ?? '',
                          items: [
                            for (final option in f.options!.entries)
                              DropdownMenuItem(
                                value: option.key,
                                child: Text(
                                  option.value,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                        ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () {
            if (key.currentState?.validate() != true) return;
            key.currentState!.save();
            Navigator.pop(ctx, values);
          },
          child: const Text('Продолжить'),
        ),
      ],
    ),
  );
}
