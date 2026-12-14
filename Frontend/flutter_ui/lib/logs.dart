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
              final entries = latest['entries'] as List? ?? const [];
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
                  Expanded(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 72),
                            itemCount: entries.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 4),
                            itemBuilder: (_, i) =>
                                line(entries[i] as Map, colors),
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
                                  onPressed: () =>
                                      _android.invokeMethod<void>('clearLogs'),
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
          _pill(
            tag.toUpperCase(),
            entry['error'] == true ? colors.error : colors.accent,
            colors,
          ),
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
