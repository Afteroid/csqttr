import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'palette.dart';

const _events = EventChannel('csqtt/logs');
const _android = MethodChannel('csqtt/android');

class LogScreen extends StatefulWidget {
  const LogScreen({super.key});
  @override
  State<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<LogScreen> {
  late final _updates = _events.receiveBroadcastStream();
  final _enabled = {'ERR', 'WARN', 'INFO'};
  int? _clearedThrough;

  Future<void> _clear(List<Map> entries) async {
    final prior = _clearedThrough;
    var watermark = prior ?? -1;
    for (final entry in entries) {
      final id = entry['id'];
      if (id is int && id > watermark) watermark = id;
    }
    setState(() => _clearedThrough = watermark);
    try {
      final confirmed = await _android.invokeMethod<int>('clearLogs');
      if (mounted && confirmed != null && confirmed > (_clearedThrough ?? -1)) {
        setState(() => _clearedThrough = confirmed);
      }
    } on PlatformException {
      if (!mounted || _clearedThrough != watermark) return;
      setState(() => _clearedThrough = prior);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Не удалось очистить логи')));
    }
  }

  String _severity(Map entry) {
    if (entry['error'] == true || entry['level'] == 'ERR') return 'ERR';
    if (entry['level'] == 'WARN' ||
        RegExp(
          r'\[(WARN(?:ING)?|RETRY|ПРЕДУПРЕЖДЕНИЕ)\]',
          caseSensitive: false,
        ).hasMatch(entry['message'] as String? ?? ''))
      return 'WARN';
    return 'INFO';
  }

  static final _tagPattern = RegExp(r'^\[([^\]]{1,24})\]\s*');
  static final _ansi = RegExp(r'\x1b\[[0-9;]*m');

  @override
  Widget build(BuildContext context) {
    final colors = CsqttColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: ColoredBox(
          color: colors.bottomSurface,
          child: StreamBuilder<dynamic>(
            stream: _updates,
            builder: (context, snapshot) {
              final latest = snapshot.data as Map? ?? const {};
              final entries = (latest['entries'] as List? ?? const [])
                  .cast<Map>()
                  .where((entry) {
                    final id = entry['id'];
                    return _clearedThrough == null ||
                        (id is int && id > _clearedThrough!);
                  })
                  .toList();
              final counts = {'ERR': 0, 'WARN': 0, 'INFO': 0};
              for (final entry in entries) {
                final level = _severity(entry);
                counts[level] = counts[level]! + (entry['count'] as int? ?? 1);
              }
              final visible = entries
                  .where((entry) => _enabled.contains(_severity(entry)))
                  .toList();
              return Column(
                children: [
                  ColoredBox(
                    color: colors.surfaceElevated,
                    child: SizedBox(
                      width: double.infinity,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Text(
                          latest['stats'] as String? ?? 'Ожидание данных...',
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      children: [
                        for (final (key, label) in [
                          ('ERR', 'Ошибки'),
                          ('WARN', 'Предупреждения'),
                          ('INFO', 'Инфо'),
                        ])
                          FilterChip(
                            visualDensity: VisualDensity.compact,
                            selected: _enabled.contains(key),
                            label: Text('$label ${counts[key]}'),
                            onSelected: (checked) => setState(() {
                              if (checked) {
                                _enabled.add(key);
                              } else {
                                _enabled.remove(key);
                              }
                            }),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 72),
                            itemCount: visible.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 4),
                            itemBuilder: (_, i) => line(visible[i], colors),
                          ),
                        ),
                        Align(
                          alignment: Alignment.bottomRight,
                          child: Padding(
                            padding: const EdgeInsets.only(
                              right: 16,
                              bottom: 14,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Очистить логи',
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: entries.isEmpty
                                      ? null
                                      : () => _clear(entries),
                                ),
                                IconButton(
                                  tooltip: 'Скопировать логи',
                                  icon: const Icon(Icons.content_copy),
                                  onPressed: entries.isEmpty
                                      ? null
                                      : () async {
                                          final text = await _android
                                              .invokeMethod<String>('copyLogs');
                                          if (text != null)
                                            await Clipboard.setData(
                                              ClipboardData(text: text),
                                            );
                                          if (context.mounted)
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              const SnackBar(
                                                content: Text(
                                                  'Логи скопированы',
                                                ),
                                              ),
                                            );
                                        },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget line(Map entry, CsqttColors colors) {
    final message = (entry['message'] as String? ?? '').replaceAll(_ansi, '');
    final prefix = _tagPattern.firstMatch(message);
    final tag = prefix?.group(1) ?? entry['level'] as String? ?? 'LOG';
    final body = prefix == null ? message : message.substring(prefix.end);
    final repeats = entry['count'] as int? ?? 1;
    return Padding(
      key: ValueKey(entry['id']),
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          _pill(tag.toUpperCase(), switch (_severity(entry)) {
            'ERR' => colors.error,
            'WARN' => colors.warning,
            _ => colors.accent,
          }, colors),
          Expanded(
            child: Text(
              body,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                height: 17 / 12,
                color: colors.textPrimary,
              ),
            ),
          ),
          if (repeats > 1) _pill('X$repeats', colors.textSecondary, colors),
        ],
      ),
    );
  }

  Widget _pill(String label, Color text, CsqttColors colors) => DecoratedBox(
    decoration: BoxDecoration(
      color: colors.surfaceElevated,
      borderRadius: BorderRadius.circular(30),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Text(
        label,
        style: TextStyle(
          color: text,
          fontSize: 10,
          fontFamily: 'monospace',
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}
