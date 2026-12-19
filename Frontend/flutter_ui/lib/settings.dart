import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'components.dart';
import 'glass.dart';
import 'features.dart';
import 'palette.dart';

typedef ChangeSetting =
    Future<void> Function(String key, Object value, {bool ack});

const _EASTER_EGG_KEY = 'luminescq_click_count';
const _EASTER_EGG_THRESHOLD = 69;
const _ASSETS_SWAPPED_KEY = 'luminescq_assets_swapped';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.data,
    required this.onChange,
    required this.onAction,
    required this.onRepository,
    required this.tunnelBusy,
    this.peerEnabled = false,
    this.peerVpnRunning = false,
    this.onPeerChange,
  });

  final Map<Object?, Object?> data;
  final ChangeSetting onChange;
  final Future<void> Function(String) onAction;
  final VoidCallback onRepository;
  final bool tunnelBusy;
  final bool peerEnabled, peerVpnRunning;
  final ValueChanged<bool>? onPeerChange;

  @override
  Widget build(BuildContext context) {
    final colors = CsqttColors.of(context);
    final owner = data['owner'] == true;
    final workspace = data['auth'] == 'workspace';
    final version = data['version'] as String? ?? '';

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: ListView(
          padding: const EdgeInsets.only(bottom: 28),
          children: [
            CsqttPanel(
              padding: const EdgeInsets.all(18),
              child: Row(
                spacing: 14,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        const Text('CSQTTR', style: v2Heading),
                        FrostButton(
                          height: 34,
                          radius: 25,
                          blur: false,
                          onTap: onRepository,
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 6,
                            children: [
                              CsqttIcon('github', size: 16),
                              Text(
                                'GitHub',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  RepaintBoundary(
                    child: SizedBox.square(
                      dimension: 88,
                      child: CustomPaint(
                        painter: CsqttGeometry(
                          data['badge'] as List<double>?,
                          colors.contrast,
                        ),
                        child: Center(
                          child: Text(
                            'V $version',
                            maxLines: 1,
                            style: TextStyle(
                              color: colors.onContrast,
                              fontFamily: 'Travels',
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                              letterSpacing: .5,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (onPeerChange != null) ...[
              _section(context, 'P2P'),
              CsqttPanel(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: SwitchListTile(
                  value: peerEnabled,
                  onChanged: onPeerChange,
                  title: const Text('Делиться соединением'),
                  subtitle: Text(
                    !peerEnabled
                        ? 'Выкл. Устройство не публикуется в сети.'
                        : peerVpnRunning
                        ? 'Устройство доступно как пир для панелей сети.'
                        : 'Ожидает подключения CSQTTR VPN.',
                  ),
                ),
              ),
            ],
            _section(context, 'Подключение'),
            Row(
              spacing: 8,
              children: [
                for (final (label, selected) in [
                  ('Владелец', owner),
                  ('Участник', !owner),
                ])
                  Expanded(
                    child: FrostButton(
                      color: selected ? colors.contrast : colors.bottomSurface,
                      semanticsLabel: label,
                      selected: selected,
                      onTap: selected ? null : () => onChange('owner', !owner),
                      child: Text(
                        label,
                        style: TextStyle(
                          color: selected
                              ? colors.onContrast
                              : colors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (!owner) _toggle('Логи участника', 'showLogs'),
            if (data['auth'] != 'auto_js')
              _toggle(
                'Экстра потоки',
                'extraWorkers',
                enabled: !tunnelBusy,
                info: () => _info(
                  context,
                  'Экстра потоки',
                  'Дополнительные потоки для текущего профиля.',
                ),
              ),
            if (!workspace &&
                (data['vkAuthorized'] == true || data['auth'] == 'auto_js'))
              _action(
                'VK авторизация',
                data['vkAuthorized'] == true ? 'Аккаунты' : 'Войти',
                () async {
                  if (!tunnelBusy) {
                    await showVkAccounts(context);
                    await onAction('refresh');
                  }
                },
              ),
            _option(
              context,
              'Режим работы',
              'auth',
              {
                'vkcalls': 'Авто',
                if (data['linkHasHashes'] != true) 'auto_js': 'Авто ВК',
                'workspace': 'VK Workspace',
                'max': 'MAX',
                'dion': 'Дион',
              },
              enabled: !tunnelBusy,
              fallback: 'Выбрать',
              info: () => _info(
                context,
                'Режим работы',
                'Сервис, через который текущий профиль получает данные подключения.',
              ),
            ),
            _option(context, 'Маскировка', 'srtp', const {
              'wrap-srtp': 'WRAP-SRTP',
              'dtls-srtp': 'DTLS-SRTP',
              'auto': 'Авто',
            }, fallback: 'Авто'),
            _option(
              context,
              'Транспорт',
              'transport',
              const {'udp': 'UDP', 'tcp_tls': 'TCP'},
              enabled: !tunnelBusy,
              info: () => _info(
                context,
                'Транспорт',
                'Транспорт соединения с TURN. Gooby доступен в режиме TCP.',
              ),
            ),
            _option(
              context,
              'DNS для VPN',
              'vpnDns',
              const {'server': 'Как на сервере', 'cloudflare': 'Cloudflare'},
              enabled: !tunnelBusy,
              fallback: 'Как на сервере',
              info: () => _info(
                context,
                'DNS для VPN',
                'Эта настройка действует только для текущего профиля. DNS-запросы остаются внутри VPN.',
              ),
            ),
            if (data['transport'] == 'tcp_tls') ...[
              _toggle('Gooby', 'gooby', enabled: !tunnelBusy),
              if (data['gooby'] == true)
                _option(
                  context,
                  'Стратегия Gooby',
                  'strategy',
                  const {
                    'current': 'Текущая',
                    'gentle': 'Мягкая',
                    'extended': 'Расширенная',
                  },
                  enabled: !tunnelBusy,
                  fallback: 'Текущая',
                ),
            ],
            if (data['auth'] == 'dion')
              _action(
                'Аккаунт Диона',
                data['dionAuthorized'] == true ? 'Подключён' : 'Войти',
                () {
                  if (!tunnelBusy) {
                    if (data['dionAuthorized'] != true) {
                      onAction('dionLogin');
                    } else {
                      showDialog<void>(
                        context: context,
                        builder: (dialog) => AlertDialog(
                          title: const Text('Аккаунт Диона'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(dialog),
                              child: const Text('Закрыть'),
                            ),
                            TextButton(
                              onPressed: () {
                                Navigator.pop(dialog);
                                onAction('dionLogout');
                              },
                              child: const Text('Выйти'),
                            ),
                          ],
                        ),
                      );
                    }
                  }
                },
              ),
            if (data['auth'] == 'max')
              _action('Привязка MAX', 'Настроить', () {
                if (!tunnelBusy) showMaxBinding(context);
              }),
            if (data['participant'] != true)
              _action(
                'TURN подсети',
                'Настроить',
                () => showTurnSettings(context),
              ),
            _option(context, 'Отпечаток', 'fingerprint', const {
              'chrome': 'Chrome',
              'safari': 'Safari',
              'firefox': 'Firefox',
              'edge': 'Edge',
              'opera': 'Opera',
            }, fallback: 'Firefox'),
            _toggle(
              'Автопауза при Wi-Fi',
              'pauseWifi',
              info: () => _info(
                context,
                'Автопауза при Wi-Fi',
                'При подключении к выбранной сети туннель приостанавливается.',
              ),
            ),
            _section(context, 'Приложение', top: 4),
            _toggle('Логи', 'logging'),
            _option(context, 'Тема оформления', 'theme', const {
              'system': 'Системная',
              'dark': 'Тёмная',
              'light': 'Светлая',
            }, fallback: 'Светлая'),
            _action(
              'Импорт и экспорт',
              'Открыть',
              () => showConfigTransfer(context),
            ),
            _action(
              'О проекте',
              null,
              () => showAboutDialog(
                context: context,
                applicationName: 'CSQTTR',
                applicationVersion: data['version'] as String?,
                children: [
                  TextButton(
                    onPressed: onRepository,
                    child: const Text('Репозиторий проекта'),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Команда проекта\n'
                    'amurcanov, Sanity Protocol, Fikisq, luminescq, '
                    'Endlad7373, w3struk, Afteroid и ttrroyy',
                  ),
                ],
              ),
            ),
            _action('Доп. ссылки', null, () => showCommunityLinks(context)),
            Padding(
              padding: const EdgeInsets.only(top: 32),
              child: Center(child: _LuminescqEasterEgg(colors: colors)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(BuildContext context, String title, {double top = 14}) =>
      Padding(
        padding: EdgeInsets.only(left: 4, top: top, bottom: 8),
        child: Text(
          title,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 1,
            color: CsqttColors.of(context).textSecondary,
          ),
        ),
      );

  Widget _toggle(
    String title,
    String key, {
    bool enabled = true,
    VoidCallback? info,
  }) => _Row(
    title: title,
    enabled: enabled,
    info: info,
    trailing: CsqttSwitch(
      label: title,
      value: data[key] == true,
      onChanged: enabled ? (value) => onChange(key, value) : null,
    ),
  );

  Widget _action(String title, String? action, VoidCallback onTap) => _Row(
    title: title,
    onTap: onTap,
    trailing: Builder(
      builder: (context) => Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 24,
        children: [
          if (action != null)
            Text(
              action,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: CsqttColors.of(context).textSecondary,
              ),
            ),
          Icon(
            Icons.chevron_right,
            size: 16,
            color: CsqttColors.of(context).textSecondary,
          ),
        ],
      ),
    ),
  );

  Widget _option(
    BuildContext context,
    String title,
    String key,
    Map<String, String> labels, {
    bool enabled = true,
    String? fallback,
    VoidCallback? info,
  }) => _Row(
    title: title,
    enabled: enabled,
    info: info,
    trailing: Builder(
      builder: (anchor) => FrostButton(
        height: 34,
        blur: false,
        semanticsLabel:
            '$title: ${labels[data[key]] ?? fallback ?? labels.values.first}',
        onTap: !enabled
            ? null
            : () async {
                final selected = await frostMenu<String>(
                  anchor,
                  width: 185,
                  child: Builder(
                    builder: (menu) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final option in labels.entries)
                          ListTile(
                            dense: true,
                            title: Text(option.value, style: v2Label),
                            onTap: () => Navigator.pop(menu, option.key),
                          ),
                      ],
                    ),
                  ),
                );
                if (selected == null || !context.mounted) return;
                final askTcp =
                    key == 'transport' &&
                    selected == 'tcp_tls' &&
                    data['tcpAcknowledged'] != true;
                final askJs =
                    key == 'auth' &&
                    selected == 'auto_js' &&
                    data['autoJsAcknowledged'] != true;
                if (askTcp || askJs) {
                  final proceed = await glassDialog<bool>(
                    context,
                    (dialog) => Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 12,
                      children: [
                        Text(
                          askTcp ? 'Транспорт TCP' : 'Авто ВК',
                          style: v2Heading,
                        ),
                        Text(
                          askTcp
                              ? 'TCP может работать медленнее UDP. Продолжить?'
                              : 'Режим использует подключённый аккаунт VK. Продолжить?',
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              onPressed: () => Navigator.pop(dialog, false),
                              child: const Text('Отмена'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(dialog, true),
                              child: const Text('Продолжить'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                  if (proceed != true) return;
                }
                await onChange(key, selected, ack: askTcp || askJs);
              },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Text(
              labels[data[key]] ?? fallback ?? labels.values.first,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const Icon(Icons.keyboard_arrow_down, size: 16),
          ],
        ),
      ),
    ),
  );

  void _info(BuildContext context, String title, String body) =>
      glassDialog<void>(
        context,
        (dialog) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(title, style: v2Heading),
            Text(body),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Закрыть'),
              ),
            ),
          ],
        ),
      );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.title,
    required this.trailing,
    this.onTap,
    this.info,
    this.enabled = true,
  });

  final String title;
  final Widget trailing;
  final VoidCallback? onTap;
  final VoidCallback? info;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = CsqttColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CsqttPanel(
        radius: 14,
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(
            spacing: 10,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: v2Label.copyWith(
                    color: enabled ? colors.textPrimary : colors.textMuted,
                  ),
                ),
              ),
              if (info != null)
                Tooltip(
                  message: 'Подробнее: $title',
                  child: GestureDetector(
                    onTap: info,
                    behavior: HitTestBehavior.opaque,
                    child: SizedBox.square(
                      dimension: 30,
                      child: Center(
                        child: Icon(
                          Icons.help_outline,
                          size: 16,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _LuminescqEasterEgg extends StatefulWidget {
  const _LuminescqEasterEgg({required this.colors});

  final CsqttColors colors;

  @override
  State<_LuminescqEasterEgg> createState() => _LuminescqEasterEggState();
}

class _LuminescqEasterEggState extends State<_LuminescqEasterEgg> {
  int _clickCount = 0;
  bool _activated = false;

  @override
  void initState() {
    super.initState();
    _loadClickCount();
  }

  Future<void> _loadClickCount() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _clickCount = prefs.getInt(_EASTER_EGG_KEY) ?? 0;
      _activated = _clickCount >= _EASTER_EGG_THRESHOLD;
    });
  }

  Future<void> _incrementClick() async {
    final prefs = await SharedPreferences.getInstance();
    final newCount = _clickCount + 1;
    await prefs.setInt(_EASTER_EGG_KEY, newCount);
    setState(() {
      _clickCount = newCount;
      if (newCount >= _EASTER_EGG_THRESHOLD && !_activated) {
        _activated = true;
        _triggerAssetSwap();
      }
    });
  }

  Future<void> _triggerAssetSwap() async {
    try {
      // Copy assets from UI_TEST to app's files directory
      await _copyTestAssets();

      // Mark that assets have been swapped
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_ASSETS_SWAPPED_KEY, true);

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('🎉 Ассеты заменены! Перезапустите приложение.'),
            duration: Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ошибка замены ассетов: $e'),
            duration: Duration(seconds: 3),
          ),
        );
      }
    }
  }

  Future<void> _copyTestAssets() async {
    // Get the UI_TEST assets directory (relative to the project)
    // In a real app, we'd need to bundle these assets or download them
    // For now, we'll use the method channel to trigger native copy
    await const MethodChannel(
      'csqtt/android',
    ).invokeMethod<void>('swapAssets', {});
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: _incrementClick,
      behavior: HitTestBehavior.opaque,
      child: Text(
        _activated
            ? '🎉 design by luminescq (activated!)'
            : 'design by luminescq',
        style: TextStyle(
          color: _activated
              ? widget.colors.contrast
              : widget.colors.textSecondary,
          fontSize: 11,
          fontWeight: _activated ? FontWeight.w800 : FontWeight.normal,
        ),
      ),
    );
  }
}
