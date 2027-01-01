// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_locale.dart';
import '../../models/app_settings.dart';
import '../../models/server_profile.dart';
import '../../service/android_vpn.dart';
import '../../service/connect.dart';
import '../../service/db.dart';
import '../../service/resource_monitor.dart';
import '../../service/turn_subnets.dart';
import '../../service/vk/saved_accounts.dart';
import '../../service/vk/token.dart';
import '../../service/wifi_auto_pause.dart';
import '../widgets/v2_buttons.dart';
import '../widgets/v2_card.dart';
import '../widgets/v2_setting_row.dart';
import '../widgets/v2_text_field.dart';
import '../widgets/v2_tokens.dart';
import 'v2_dialog_container.dart';

/// Информационная шторка 1-to-1 с `V2InfoDialogs.kt`.
Future<void> showMobileTextInfoDialog(
  BuildContext context, {
  required String title,
  required String body,
}) {
  return showV2Dialog<void>(
    context: context,
    builder: (ctx) {
      final c = V2ThemeScope.of(ctx);
      return V2DialogContainer(
        title: title,
        actions: V2PillButton(
          text: S.mobGotIt,
          style: V2PillStyle.contrast,
          height: 50,
          onPressed: () => Navigator.of(ctx).pop(),
        ),
        child: Text(
          body,
          style: TextStyle(color: c.textSecondary, fontSize: 13, height: 1.45),
        ),
      );
    },
  );
}

/// Шторка версии, выезжающая снизу, с растянутой анимированной змейкой и «Что нового».
Future<void> showMobileVersionSheet(BuildContext context, String version) {
  final cleanVersion = version.replaceFirst(RegExp(r'^[Vv]\s*'), '').trim();
  return showV2BottomSheet<void>(
    context: context,
    builder: (ctx) => _MobileVersionBottomSheet(cleanVersion: cleanVersion),
  );
}

class _MobileVersionBottomSheet extends StatelessWidget {
  const _MobileVersionBottomSheet({required this.cleanVersion});

  final String cleanVersion;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final mq = MediaQuery.of(context);
    final items = S.mobChangelogItems;
    final bottomPad = mq.padding.bottom + mq.viewInsets.bottom;

    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: 480,
          maxHeight: mq.size.height * 0.88,
        ),
        decoration: BoxDecoration(
          color: c.bottomSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(
            top: BorderSide(color: c.outline.withValues(alpha: 0.7), width: 1),
          ),
        ),
        padding: EdgeInsets.fromLTRB(20, 10, 20, 20 + bottomPad),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: c.textMuted.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(V2Radii.pill),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Text(
                        S.mobVersionSheetTitle,
                        style: TextStyle(
                          fontFamily: V2Fonts.unbounded,
                          color: c.textPrimary,
                          fontSize: 16,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: c.contrast,
                          borderRadius: BorderRadius.circular(V2Radii.pill),
                        ),
                        child: Text(
                          'v$cleanVersion',
                          style: TextStyle(
                            fontFamily: V2Fonts.version,
                            color: c.onContrast,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                V2CircleIconButton(
                  icon: Icons.close_rounded,
                  size: 38,
                  iconSize: 18,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      child: _AnimatedWavyDivider(),
                    ),
                    const SizedBox(height: 14),
                    V2Card(
                      color: c.field,
                      borderRadius: V2Radii.dialog,
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              Text(
                                S.mobWhatsNewIn,
                                style: TextStyle(
                                  fontFamily: V2Fonts.display,
                                  color: c.textPrimary,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: c.contrast,
                                  borderRadius: BorderRadius.circular(
                                    V2Radii.pill,
                                  ),
                                ),
                                child: Text(
                                  'v$cleanVersion',
                                  style: TextStyle(
                                    fontFamily: V2Fonts.version,
                                    color: c.onContrast,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          for (var i = 0; i < items.length; i++) ...[
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '•',
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    items[i],
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 14,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (i < items.length - 1) ...[
                              const SizedBox(height: 10),
                              Divider(
                                height: 1,
                                thickness: 0.8,
                                color: c.outline.withValues(alpha: 0.5),
                              ),
                              const SizedBox(height: 10),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AnimatedWavyDivider extends StatefulWidget {
  const _AnimatedWavyDivider();

  @override
  State<_AnimatedWavyDivider> createState() => _AnimatedWavyDividerState();
}

class _AnimatedWavyDividerState extends State<_AnimatedWavyDivider>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final color = c.textMuted.withValues(alpha: 0.5);

    return SizedBox(
      height: 18,
      width: double.infinity,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => CustomPaint(
          painter: _WavyDividerPainter(
            color: color,
            progress: _controller.value,
          ),
        ),
      ),
    );
  }
}

class _WavyDividerPainter extends CustomPainter {
  _WavyDividerPainter({required this.color, required this.progress});

  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    // Волна как в Material Design плеере: плавный бегущий сдвиг фазы без переливания цвета.
    const waveLen = 44.0;
    final amp = (size.height - 4.0) * 0.45;
    final centerY = size.height / 2;
    final phase = progress * waveLen;
    var x = -waveLen + phase;
    final path = Path()..moveTo(x, centerY);
    while (x < size.width + waveLen) {
      path.cubicTo(
        x + waveLen * 0.16,
        centerY - amp,
        x + waveLen * 0.34,
        centerY - amp,
        x + waveLen * 0.5,
        centerY,
      );
      path.cubicTo(
        x + waveLen * 0.66,
        centerY + amp,
        x + waveLen * 0.84,
        centerY + amp,
        x + waveLen,
        centerY,
      );
      x += waveLen;
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.1
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WavyDividerPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

/// 6-слотовый редактор ручных VK-хешей (1-to-1 с `V2HashesDialog.kt`).
Future<void> showMobileHashesDialog(
  BuildContext context,
  String initialHashes,
) {
  return showV2Dialog<void>(
    context: context,
    builder: (_) => _MobileHashesDialog(initialHashes: initialHashes),
  );
}

class _MobileHashesDialog extends StatefulWidget {
  const _MobileHashesDialog({required this.initialHashes});

  final String initialHashes;

  @override
  State<_MobileHashesDialog> createState() => _MobileHashesDialogState();
}

class _MobileHashesDialogState extends State<_MobileHashesDialog> {
  late final List<TextEditingController> _ctrls;

  static String _stripVkUrl(String raw) {
    final trimmed = raw.replaceAll(RegExp(r'\s+'), '');
    final idx = trimmed.lastIndexOf('/');
    if (trimmed.contains('vk.com/') && idx >= 0 && idx + 1 < trimmed.length) {
      return trimmed.substring(idx + 1).split('?').first;
    }
    return trimmed;
  }

  @override
  void initState() {
    super.initState();
    final parts = widget.initialHashes
        .split(RegExp(r'[,;\s\n\r]+'))
        .map(_stripVkUrl)
        .where((e) => e.isNotEmpty)
        .toList();
    _ctrls = List.generate(
      6,
      (i) => TextEditingController(text: i < parts.length ? parts[i] : ''),
    );
  }

  @override
  void dispose() {
    for (final c in _ctrls) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pasteInto(int index) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text ?? '';
    final cleaned = _stripVkUrl(raw);
    if (cleaned.isEmpty) return;
    setState(() {
      _ctrls[index].text = cleaned;
    });
  }

  Future<void> _save() async {
    final cleaned = _ctrls
        .map((c) => _stripVkUrl(c.text.trim()))
        .where((e) => e.isNotEmpty)
        .toSet()
        .join(',');
    await DbService.updateSettings((s) => s..customHashes = cleaned);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return V2DialogContainer(
      title: S.mobManualHashes,
      subtitle: S.mobManualHashesHint,
      icon: Icons.phone_rounded,
      actions: Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: S.cancelButton,
              style: V2PillStyle.outline,
              height: 50,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          const SizedBox(width: V2Spacing.sm),
          Expanded(
            child: V2PillButton(
              text: S.save,
              style: V2PillStyle.contrast,
              height: 50,
              onPressed: _save,
            ),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < 6; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            V2TextField(
              controller: _ctrls[i],
              hint: 'https://vk.com/call/join/...',
              onChanged: (_) => setState(() {}),
              trailing: _ctrls[i].text.isEmpty
                  ? V2SquareIconButton(
                      icon: Icons.content_paste_rounded,
                      size: 38,
                      iconSize: 18,
                      backgroundColor: Colors.transparent,
                      iconColor: c.textSecondary,
                      onPressed: () => _pasteInto(i),
                    )
                  : V2SquareIconButton(
                      icon: Icons.close_rounded,
                      size: 38,
                      iconSize: 18,
                      backgroundColor: Colors.transparent,
                      iconColor: c.textMuted,
                      onPressed: () => setState(() => _ctrls[i].clear()),
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

Future<bool> showMobileVkLogoutDialog(BuildContext context) async {
  final confirmed = await showV2Dialog<bool>(
    context: context,
    builder: (ctx) => V2DialogContainer(
      title: S.mobVkLogout,
      subtitle: S.mobVkLogoutConfirm,
      icon: Icons.logout_rounded,
      actions: Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: S.cancelButton,
              style: V2PillStyle.outline,
              height: 50,
              onPressed: () => Navigator.of(ctx).pop(false),
            ),
          ),
          const SizedBox(width: V2Spacing.sm),
          Expanded(
            child: V2PillButton(
              text: S.mobVkLogoutAction,
              style: V2PillStyle.contrast,
              height: 50,
              onPressed: () async {
                await VkToken.delete();
                if (ctx.mounted) Navigator.of(ctx).pop(true);
              },
            ),
          ),
        ],
      ),
      child: const SizedBox.shrink(),
    ),
  );
  return confirmed == true;
}

/// Управление несколькими сохранёнными VK-аккаунтами.
Future<void> showMobileVkAccountsDialog(BuildContext context) {
  return showV2Dialog<void>(
    context: context,
    builder: (_) => const _MobileVkAccountsDialog(),
  );
}

class _MobileVkAccountsDialog extends StatefulWidget {
  const _MobileVkAccountsDialog();

  @override
  State<_MobileVkAccountsDialog> createState() =>
      _MobileVkAccountsDialogState();
}

class _MobileVkAccountsDialogState extends State<_MobileVkAccountsDialog> {
  List<String> _ids = const [];
  String? _activeToken;
  String? _activeId;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final ids = await SavedVkAccounts.listIds();
    final active = (await VkToken.readWithStatus()).token;
    String? matchedId;
    if (active != null && active.isNotEmpty) {
      for (final id in ids) {
        final t = await SavedVkAccounts.readToken(id);
        if (t == active) {
          matchedId = id;
          break;
        }
      }
    }
    if (mounted) {
      setState(() {
        _ids = ids;
        _activeToken = active;
        _activeId = matchedId;
      });
    }
  }

  Future<void> _switchTo(String id) async {
    final tok = await SavedVkAccounts.readToken(id);
    if (tok == null || tok.isEmpty) return;
    await VkToken.save(tok);
    await _reload();
  }

  Future<void> _addAccount() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final err = await VkToken.login();
      if (!mounted) return;
      if (err != null) {
        showMobileToast(context, err, isError: true);
      } else {
        final tok = (await VkToken.readWithStatus()).token;
        if (tok != null && tok.isNotEmpty) {
          final id = DateTime.now().millisecondsSinceEpoch.toString();
          await SavedVkAccounts.remember(id, tok);
        }
        if (!mounted) return;
        showMobileToast(context, S.mobVkSignedIn);
      }
      await _reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return V2DialogContainer(
      title: S.mobVkAccountsTitle,
      icon: Icons.people_outline_rounded,
      actions: V2PillButton(
        text: S.mobVkAddAccount,
        style: V2PillStyle.contrast,
        loading: _busy,
        height: 48,
        onPressed: _addAccount,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_ids.isEmpty)
            V2Card(
              color: c.field,
              padding: const EdgeInsets.all(14),
              child: Text(
                _activeToken != null && _activeToken!.isNotEmpty
                    ? S.vkStatusAuthorized
                    : S.vkStatusGuest,
                style: TextStyle(color: c.textSecondary, fontSize: 13),
              ),
            )
          else
            for (final id in _ids) ...[
              V2Card(
                color: id == _activeId ? c.surfaceElevated : c.field,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                onTap: () => _switchTo(id),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        S.mobVkAccountLabel(id),
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (id == _activeId)
                      Text(
                        S.mobVkAccountActive,
                        style: TextStyle(
                          color: c.success,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    else
                      Text(
                        S.mobVkAccountSwitch,
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () async {
                        await SavedVkAccounts.forget(id);
                        await _reload();
                      },
                      child: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: c.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
        ],
      ),
    );
  }
}

/// Выбор TURN подсетей с замером RTT 1-to-1 с `V2TurnSubnetsDialog.kt`.
Future<void> showMobileTurnSubnetsDialog(
  BuildContext context,
  AppSettings settings,
) {
  return showV2Dialog<void>(
    context: context,
    builder: (_) => _MobileTurnSubnetsDialog(settings: settings),
  );
}

class _MobileTurnSubnetsDialog extends StatefulWidget {
  const _MobileTurnSubnetsDialog({required this.settings});

  final AppSettings settings;

  @override
  State<_MobileTurnSubnetsDialog> createState() =>
      _MobileTurnSubnetsDialogState();
}

class _MobileTurnSubnetsDialogState extends State<_MobileTurnSubnetsDialog> {
  late String _selectedId;
  late String _ipLimit;
  late final TextEditingController _customCtrl;
  final Map<String, int?> _pings = {};
  final Set<String> _pinging = {};
  bool _isPinging = false;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.settings.zzTurnSubnetId;
    _ipLimit = widget.settings.zzTurnSubnetIpLimit;
    _customCtrl = TextEditingController(text: widget.settings.zzCustomTurnIps);
  }

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  Future<void> _startPing() async {
    if (_isPinging) return;
    final limit = int.tryParse(_ipLimit);
    final eligible = TurnSubnetRegistry.subnets
        .where((s) => limit == null || s.count >= limit)
        .toList();
    setState(() {
      _isPinging = true;
      _pings.clear();
      _pinging.clear();
    });
    for (final subnet in eligible) {
      if (!mounted) return;
      setState(() => _pinging.add(subnet.id));
      final rtt = await TurnSubnetProbe.measureSubnetRtt(subnet.ips);
      if (!mounted) return;
      setState(() {
        _pinging.remove(subnet.id);
        _pings[subnet.id] = rtt?.round() ?? -1;
      });
    }
    if (mounted) setState(() => _isPinging = false);
  }

  Color _pingColor(V2ColorScheme c, String id) {
    final ping = _pings[id];
    if (ping == null) return c.textSecondary;
    if (ping <= 0) return c.error;
    if (ping < 60) return c.success;
    if (ping < 120) return c.warning;
    return c.error;
  }

  Future<void> _save() async {
    final customIps = _customCtrl.text
        .split(RegExp(r'[,;\s\n\r]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .join(',');
    await DbService.updateSettings((s) {
      s.zzTurnSubnetId = _selectedId;
      s.zzTurnSubnetIpLimit = _ipLimit;
      s.zzCustomTurnIps = customIps;
      return s;
    });
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final limitInt = int.tryParse(_ipLimit);

    return V2DialogContainer(
      title: S.mobTurnSubnetsTitle,
      icon: Icons.dns_rounded,
      actions: Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: _isPinging
                  ? S.mobTurnSubnetsPinging
                  : S.mobTurnSubnetsCheckPing,
              style: V2PillStyle.outline,
              enabled: !_isPinging,
              height: 48,
              onPressed: _startPing,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: V2PillButton(
              text: S.save,
              style: V2PillStyle.contrast,
              height: 48,
              onPressed: _save,
            ),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            S.mobTurnSubnetsDesc,
            style: TextStyle(color: c.textSecondary, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 12),
          for (final subnet in TurnSubnetRegistry.subnets) ...[
            Builder(
              builder: (context) {
                final eligible = limitInt == null || subnet.count >= limitInt;
                final checked = eligible && _selectedId == subnet.id;
                final isChecking = _pinging.contains(subnet.id);
                final ping = _pings[subnet.id];

                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: V2Card(
                    onTap: eligible
                        ? () => setState(
                            () => _selectedId = checked ? '' : subnet.id,
                          )
                        : null,
                    color: eligible
                        ? (checked ? c.surfaceElevated : c.field)
                        : c.field.withValues(alpha: 0.45),
                    borderRadius: V2Radii.row,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                subnet.title,
                                style: TextStyle(
                                  color: eligible ? c.textPrimary : c.textMuted,
                                  fontSize: 15,
                                  fontWeight: checked
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                ),
                              ),
                              Text(
                                S.mobTurnSubnetsPoolCount(subnet.count),
                                style: TextStyle(
                                  color: eligible
                                      ? c.textSecondary
                                      : c.textMuted.withValues(alpha: 0.6),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (eligible && isChecking) ...[
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: c.textSecondary,
                            ),
                          ),
                          const SizedBox(width: 12),
                        ] else if (eligible && ping != null) ...[
                          Text(
                            ping > 0 ? '${ping}ms' : '—',
                            style: TextStyle(
                              color: _pingColor(c, subnet.id),
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                        V2Switch(
                          checked: checked,
                          enabled: eligible,
                          onChanged: (v) =>
                              setState(() => _selectedId = v ? subnet.id : ''),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
          V2DropdownSetting(
            title: S.mobTurnSubnetsIpLimit,
            value: _ipLimit,
            options: const ['ALL', '1', '2', '4', '9'],
            optionLabel: (v) => v == 'ALL' ? S.mobTurnSubnetsLimitAll : v,
            onSelected: (v) {
              setState(() {
                _ipLimit = v;
                final lim = int.tryParse(v);
                if (lim != null) {
                  final cur = TurnSubnetRegistry.getSubnet(_selectedId);
                  if (cur == null || cur.count < lim) {
                    final firstMatch = TurnSubnetRegistry.subnets
                        .where((s) => s.count >= lim)
                        .firstOrNull;
                    if (firstMatch != null) _selectedId = firstMatch.id;
                  }
                }
              });
            },
          ),
          const SizedBox(height: 10),
          V2TextField(
            controller: _customCtrl,
            hint: S.mobTurnSubnetsCustomHint,
          ),
        ],
      ),
    );
  }
}

/// Диалог Wi-Fi сетей для автопаузы 1-to-1 с `V2WifiNetworksDialog.kt`.
Future<void> showMobileWifiNetworksDialog(
  BuildContext context,
  AppSettings settings,
) {
  return showV2Dialog<void>(
    context: context,
    builder: (_) => _MobileWifiNetworksDialog(settings: settings),
  );
}

class _MobileWifiNetworksDialog extends StatefulWidget {
  const _MobileWifiNetworksDialog({required this.settings});

  final AppSettings settings;

  @override
  State<_MobileWifiNetworksDialog> createState() =>
      _MobileWifiNetworksDialogState();
}

class _MobileWifiNetworksDialogState extends State<_MobileWifiNetworksDialog> {
  final _manualCtrl = TextEditingController();
  late String _mode;
  late Set<String> _selectedSsids;
  WifiStateSnapshot _wifi = const WifiStateSnapshot();

  @override
  void initState() {
    super.initState();
    _mode = widget.settings.zzWifiMode;
    _selectedSsids = decodeWifiSsids(widget.settings.zzWifiSelectedSsids);
    _refreshWifi();
  }

  @override
  void dispose() {
    _manualCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshWifi() async {
    if (!Platform.isAndroid) return;
    final snap = await AndroidWifi.getState();
    if (mounted) setState(() => _wifi = snap);
  }

  Future<void> _persistSsids(Set<String> next) async {
    setState(() => _selectedSsids = next);
    await DbService.updateSettings((s) {
      s.zzWifiSelectedSsids = encodeWifiSsids(next);
      return s;
    });
  }

  Future<void> _setMode(String mode) async {
    setState(() => _mode = mode);
    await DbService.updateSettings((s) => s..zzWifiMode = mode);
  }

  String _modeLabel(String m) => switch (m) {
    'blacklist' => S.mobWifiModeBlacklist,
    'whitelist' => S.mobWifiModeWhitelist,
    _ => S.mobWifiModeAll,
  };

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final activeSsid = normalizeWifiSsid(_wifi.ssid);
    final sortedSsids = _selectedSsids.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    return V2DialogContainer(
      title: S.mobWifiNetworksDialogTitle,
      subtitle: S.mobWifiNetworksDialogSub,
      actions: V2PillButton(
        text: S.mobDoneAction,
        style: V2PillStyle.contrast,
        height: 50,
        onPressed: () => Navigator.of(context).pop(),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          V2DropdownSetting(
            title: S.mobWifiModeLabel,
            value: _mode,
            options: const ['all', 'blacklist', 'whitelist'],
            optionLabel: _modeLabel,
            onSelected: _setMode,
          ),
          const SizedBox(height: V2Spacing.sm),
          V2Card(
            color: c.field,
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        S.mobWifiCurrentNetwork,
                        style: TextStyle(color: c.textMuted, fontSize: 11),
                      ),
                      Text(
                        activeSsid ??
                            (_wifi.hasLocationPermission
                                ? S.mobWifiNoConnection
                                : S.mobWifiNeedLocation),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (activeSsid != null && !_selectedSsids.contains(activeSsid))
                  V2PillButton(
                    text: S.mobWifiAddBtn,
                    style: V2PillStyle.outline,
                    height: 40,
                    fontSize: 13,
                    onPressed: () =>
                        _persistSsids({..._selectedSsids, activeSsid}),
                  )
                else if (activeSsid != null)
                  Text(
                    S.mobWifiAdded,
                    style: TextStyle(color: c.textMuted, fontSize: 12),
                  )
                else if (!_wifi.hasLocationPermission && Platform.isAndroid)
                  V2PillButton(
                    text: S.mobWifiAllowLocation,
                    style: V2PillStyle.outline,
                    height: 40,
                    fontSize: 13,
                    onPressed: () async {
                      await AndroidWifi.requestLocationPermission();
                      await _refreshWifi();
                    },
                  ),
              ],
            ),
          ),
          if (!_wifi.hasLocationPermission && Platform.isAndroid) ...[
            const SizedBox(height: V2Spacing.xs),
            Text(
              S.mobWifiLocationHint,
              style: TextStyle(color: c.textMuted, fontSize: 11, height: 1.35),
            ),
          ],
          if (sortedSsids.isNotEmpty) ...[
            const SizedBox(height: V2Spacing.sm),
            for (final ssid in sortedSsids) ...[
              V2Card(
                color: c.field,
                padding: const EdgeInsets.fromLTRB(14, 2, 4, 2),
                child: SizedBox(
                  height: 44,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          ssid,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => _persistSsids(
                          _selectedSsids.where((s) => s != ssid).toSet(),
                        ),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
            ],
          ],
          const SizedBox(height: V2Spacing.sm),
          V2TextField(
            controller: _manualCtrl,
            hint: S.mobWifiSsidPlaceholder,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: V2Spacing.sm),
          V2PillButton(
            text: S.mobWifiAddNetwork,
            style: V2PillStyle.outline,
            height: 46,
            enabled: _manualCtrl.text.trim().isNotEmpty,
            onPressed: () async {
              final ssid = normalizeWifiSsid(_manualCtrl.text);
              if (ssid != null) {
                _manualCtrl.clear();
                await _persistSsids({..._selectedSsids, ssid});
              }
            },
          ),
        ],
      ),
    );
  }
}

/// Экспорт/импорт конфигурации через буфер обмена (1-to-1 с `V2ImportExportDialog.kt`).
Future<void> showMobileImportExportDialog(BuildContext context) {
  return showV2Dialog<void>(
    context: context,
    builder: (_) => const _MobileImportExportDialog(),
  );
}

class _MobileImportExportDialog extends StatefulWidget {
  const _MobileImportExportDialog();

  @override
  State<_MobileImportExportDialog> createState() =>
      _MobileImportExportDialogState();
}

class _MobileImportExportDialogState extends State<_MobileImportExportDialog> {
  bool _exportTab = true;
  bool _includeProfiles = true;
  bool _includeRouting = true;
  bool _includeSettings = true;
  bool _busy = false;

  Future<void> _copyExport() async {
    setState(() => _busy = true);
    try {
      final s = await DbService.getSettings();
      final profiles = await DbService.getProfiles();
      final data = <String, dynamic>{'version': 1};
      if (_includeProfiles) {
        data['profiles'] = profiles
            .map(
              (p) => {
                'name': p.name,
                'ip': p.ip,
                'port': p.port,
                'password': p.password,
                'power': p.power,
                'subscriptionUrl': p.subscriptionUrl,
              },
            )
            .toList();
        data['customHashes'] = s.customHashes;
      }
      if (_includeRouting) {
        data['routing'] = {
          'zDomainRouting': s.zDomainRouting,
          'zExcludeRuZones': s.zExcludeRuZones,
          'zTemplateDomains': s.zTemplateDomains,
          'zDomainWhitelist': s.zDomainWhitelist,
          'zDirectDomains': s.zDirectDomains,
          'zIpRouting': s.zIpRouting,
          'zIpWhitelist': s.zIpWhitelist,
          'zDirectIps': s.zDirectIps,
          'zAppWhitelist': s.zAppWhitelist,
          'zExcludedApps': s.zExcludedApps,
          'zWhitelistApps': s.zWhitelistApps,
        };
      }
      if (_includeSettings) {
        data['settings'] = {
          'workMode': s.workMode,
          'hashes': s.hashes,
          'masking': s.masking,
          'fingerprint': s.fingerprint,
          'extraThreads': s.extraThreads,
          'zzProvider': s.zzProvider,
          'zzTurnTransport': s.zzTurnTransport,
          'zzGoobyEnabled': s.zzGoobyEnabled,
          'zzGoobyStrategy': s.zzGoobyStrategy,
          'zzTurnSubnetId': s.zzTurnSubnetId,
          'zzTurnSubnetIpLimit': s.zzTurnSubnetIpLimit,
          'zzVpnDns': s.zzVpnDns,
          'zzBatterySaver': s.zzBatterySaver,
        };
      }
      await Clipboard.setData(
        ClipboardData(text: const JsonEncoder.withIndent('  ').convert(data)),
      );
      if (mounted) showMobileToast(context, S.mobImportExportCopied);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importFromClipboard() async {
    if (ConnectService().state != ConnectState.disconnected) {
      showMobileToast(context, S.mobStopTunnelFirst, isError: true);
      return;
    }
    final raw = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    if (raw == null || raw.isEmpty) {
      if (mounted) showMobileToast(context, S.emptyClipboard, isError: true);
      return;
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      if (mounted) {
        showMobileToast(context, S.mobImportExportBadJson, isError: true);
      }
      return;
    }
    if (decoded is! Map<String, dynamic>) {
      if (mounted) {
        showMobileToast(context, S.mobImportExportBadJson, isError: true);
      }
      return;
    }

    setState(() => _busy = true);
    try {
      if (_includeProfiles && decoded['profiles'] is List) {
        for (final item in decoded['profiles'] as List) {
          if (item is! Map) continue;
          final p = ServerProfile(
            name: item['name']?.toString(),
            ip: item['ip']?.toString(),
            port: item['port'] is int ? item['port'] as int : null,
            password: item['password']?.toString(),
            power: item['power'] is int ? item['power'] as int : 20,
            subscriptionUrl: item['subscriptionUrl']?.toString(),
          );
          if ((p.ip ?? '').isNotEmpty && p.port != null) {
            await DbService.saveProfile(p);
          }
        }
      }
      await DbService.updateSettings((s) {
        if (_includeProfiles && decoded['customHashes'] is String) {
          s.customHashes = decoded['customHashes'] as String;
        }
        if (_includeRouting && decoded['routing'] is Map) {
          final r = decoded['routing'] as Map;
          if (r['zDomainRouting'] is bool) {
            s.zDomainRouting = r['zDomainRouting'];
          }
          if (r['zExcludeRuZones'] is bool) {
            s.zExcludeRuZones = r['zExcludeRuZones'];
          }
          if (r['zTemplateDomains'] is bool) {
            s.zTemplateDomains = r['zTemplateDomains'];
          }
          if (r['zDomainWhitelist'] is bool) {
            s.zDomainWhitelist = r['zDomainWhitelist'];
          }
          if (r['zDirectDomains'] is String) {
            s.zDirectDomains = r['zDirectDomains'];
          }
          if (r['zIpRouting'] is bool) s.zIpRouting = r['zIpRouting'];
          if (r['zIpWhitelist'] is bool) s.zIpWhitelist = r['zIpWhitelist'];
          if (r['zDirectIps'] is String) s.zDirectIps = r['zDirectIps'];
          if (r['zAppWhitelist'] is bool) s.zAppWhitelist = r['zAppWhitelist'];
          if (r['zExcludedApps'] is String) {
            s.zExcludedApps = r['zExcludedApps'];
          }
          if (r['zWhitelistApps'] is String) {
            s.zWhitelistApps = r['zWhitelistApps'];
          }
        }
        // 2.5.3 exports routing under `exceptions`; accepting that schema
        // keeps clipboard migration intact across the Flutter 3.0 redesign.
        if (_includeRouting && decoded['exceptions'] is Map) {
          final r = decoded['exceptions'] as Map;
          String cleanList(Object? value, {bool domains = false}) {
            final raw = value is List ? value : (value?.toString() ?? '').split(RegExp(r'[,;\s\n\r]+'));
            return raw
                .map((e) => e.toString().trim().replaceAll(RegExp(r'''^["']+|["']+$'''), ''))
                .where((e) => e.isNotEmpty && (!domains || e.contains('.')))
                .toSet()
                .join(',');
          }
          final domainWhite = r['domain_is_whitelist'] == true;
          final ipWhite = r['ip_is_whitelist'] == true;
          final domains = cleanList(
            domainWhite ? r['direct_domains_white'] : r['direct_domains_black'],
            domains: true,
          );
          final ips = cleanList(
            ipWhite ? r['direct_ips_white'] : r['direct_ips_black'],
          );
          s.zDomainWhitelist = domainWhite;
          s.zDirectDomains = domains;
          s.zDomainRouting = r['domain_routing_enabled'] == true;
          s.zTemplateDomains = r['template_domains_enabled'] == true;
          s.zExcludeRuZones = r['exclude_ru_zones_enabled'] == true;
          s.zIpWhitelist = ipWhite;
          s.zDirectIps = ips;
          s.zIpRouting = r['ip_routing_enabled'] == true;
          s.zAppWhitelist = r['is_whitelist'] == true;
          if (r['excluded_apps'] is String) s.zExcludedApps = r['excluded_apps'];
          if (r['whitelist_apps'] is String) s.zWhitelistApps = r['whitelist_apps'];
        }
        if (_includeSettings && decoded['settings'] is Map) {
          final st = decoded['settings'] as Map;
          if (st['workMode'] is String) s.workMode = st['workMode'];
          if (st['hashes'] is String) s.hashes = st['hashes'];
          if (st['masking'] is String) s.masking = st['masking'];
          if (st['fingerprint'] is String) s.fingerprint = st['fingerprint'];
          if (st['extraThreads'] is bool) s.extraThreads = st['extraThreads'];
          if (st['zzProvider'] is String) s.zzProvider = st['zzProvider'];
          if (st['zzTurnTransport'] is String) {
            s.zzTurnTransport = st['zzTurnTransport'];
          }
          if (st['zzGoobyEnabled'] is bool) {
            s.zzGoobyEnabled = st['zzGoobyEnabled'];
          }
          if (st['zzGoobyStrategy'] is String) {
            s.zzGoobyStrategy = st['zzGoobyStrategy'];
          }
          if (st['zzTurnSubnetId'] is String) {
            s.zzTurnSubnetId = st['zzTurnSubnetId'];
          }
          if (st['zzTurnSubnetIpLimit'] is String) {
            s.zzTurnSubnetIpLimit = st['zzTurnSubnetIpLimit'];
          }
          if (st['zzVpnDns'] is String) s.zzVpnDns = st['zzVpnDns'];
          if (st['zzBatterySaver'] is bool) {
            s.zzBatterySaver = st['zzBatterySaver'];
          }
        }
        return s;
      });
      if (mounted) {
        Navigator.of(context).pop();
        showMobileToast(context, S.mobImportExportSuccess);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final any = _includeProfiles || _includeRouting || _includeSettings;
    return V2DialogContainer(
      title: S.mobImportExportTitle,
      subtitle: S.mobImportExportSub,
      icon: Icons.swap_horiz_rounded,
      actions: _exportTab
          ? V2PillButton(
              text: S.mobCopyToClipboard,
              icon: Icons.content_copy_rounded,
              style: V2PillStyle.contrast,
              enabled: any && !_busy,
              height: 50,
              onPressed: _copyExport,
            )
          : V2PillButton(
              text: S.mobImportFromClipboard,
              icon: Icons.content_paste_rounded,
              style: V2PillStyle.contrast,
              enabled: any && !_busy,
              loading: _busy,
              height: 50,
              onPressed: _importFromClipboard,
            ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: V2PillButton(
                  text: S.mobExportTab,
                  style: _exportTab
                      ? V2PillStyle.contrast
                      : V2PillStyle.outline,
                  height: 46,
                  onPressed: () => setState(() => _exportTab = true),
                ),
              ),
              const SizedBox(width: V2Spacing.sm),
              Expanded(
                child: V2PillButton(
                  text: S.mobImportTab,
                  style: !_exportTab
                      ? V2PillStyle.contrast
                      : V2PillStyle.outline,
                  height: 46,
                  onPressed: () => setState(() => _exportTab = false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _CheckLine(
            title: S.mobImportExportProfiles,
            checked: _includeProfiles,
            onChanged: (v) => setState(() => _includeProfiles = v),
            colors: c,
          ),
          const SizedBox(height: V2Spacing.xs),
          _CheckLine(
            title: S.mobImportExportRouting,
            checked: _includeRouting,
            onChanged: (v) => setState(() => _includeRouting = v),
            colors: c,
          ),
          const SizedBox(height: V2Spacing.xs),
          _CheckLine(
            title: S.mobImportExportAppSettings,
            checked: _includeSettings,
            onChanged: (v) => setState(() => _includeSettings = v),
            colors: c,
          ),
        ],
      ),
    );
  }
}

class _CheckLine extends StatelessWidget {
  const _CheckLine({
    required this.title,
    required this.checked,
    required this.onChanged,
    required this.colors,
  });

  final String title;
  final bool checked;
  final ValueChanged<bool> onChanged;
  final V2ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return V2Card(
      onTap: () => onChanged(!checked),
      color: checked ? colors.surfaceElevated : colors.field,
      borderRadius: V2Radii.row,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: checked ? colors.textPrimary : colors.textSecondary,
                fontSize: 13,
                fontWeight: checked ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: checked ? colors.contrast : Colors.transparent,
              border: Border.all(
                color: checked ? colors.contrast : colors.textMuted,
                width: 1.5,
              ),
            ),
            child: checked
                ? Icon(Icons.check_rounded, size: 14, color: colors.onContrast)
                : null,
          ),
        ],
      ),
    );
  }
}

/// Монитор ресурсов приложения (CPU, RAM PSS, скорость и трафик).
Future<void> showMobileResourcesDialog(BuildContext context) {
  return showV2Dialog<void>(
    context: context,
    builder: (_) => const _MobileResourcesDialog(),
  );
}

class _MobileResourcesDialog extends StatefulWidget {
  const _MobileResourcesDialog();

  @override
  State<_MobileResourcesDialog> createState() => _MobileResourcesDialogState();
}

class _MobileResourcesDialogState extends State<_MobileResourcesDialog> {
  @override
  void initState() {
    super.initState();
    ResourceMonitorService().acquire(detailedMemory: true);
    ResourceMonitorService().addListener(_onTick);
  }

  @override
  void dispose() {
    ResourceMonitorService().removeListener(_onTick);
    ResourceMonitorService().release();
    super.dispose();
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  String _fmtSpeed(double kbps) {
    if (kbps >= 1024) {
      return '${(kbps / 1024).toStringAsFixed(1)} ${S.mobTrafficUnitMb}${S.mobTrafficPerSec}';
    }
    return '${kbps.toStringAsFixed(0)} ${S.mobTrafficUnitKb}${S.mobTrafficPerSec}';
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final snap = ResourceMonitorService().snapshot;
    final b = snap.breakdown;

    return V2DialogContainer(
      title: S.mobResourcesTitle,
      icon: Icons.speed_rounded,
      actions: V2PillButton(
        text: S.mobClose,
        style: V2PillStyle.contrast,
        height: 48,
        onPressed: () => Navigator.of(context).pop(),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          V2SettingRow(
            title: S.mobResourcesCpu,
            trailing: Text(
              '${snap.cpuPercent.toStringAsFixed(1)}%',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 8),
          V2SettingRow(
            title: S.mobResourcesRam,
            trailing: Text(
              '${snap.ramMb.toStringAsFixed(1)} ${S.mobTrafficUnitMb}',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 8),
          V2SettingRow(
            title: S.mobResourcesSpeed,
            subtitle: S.mobTrafficTotal(
              '${snap.totalRxMb.toStringAsFixed(1)} ${S.mobTrafficUnitMb}',
              '${snap.totalTxMb.toStringAsFixed(1)} ${S.mobTrafficUnitMb}',
            ),
            trailing: Text(
              '↓${_fmtSpeed(snap.rxSpeedKbps)} · ↑${_fmtSpeed(snap.txSpeedKbps)}',
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 8),
          V2SettingRow(
            title: S.mobResourcesStreams,
            trailing: Text(
              '${snap.activeWorkers}',
              style: TextStyle(
                color: snap.isTunnelRunning ? c.success : c.textMuted,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (b.totalPssMb > 0) ...[
            const SizedBox(height: 10),
            V2Card(
              color: c.field,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    S.mobResourcesBreakdown,
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Native: ${b.nativeHeapMb.toStringAsFixed(1)} · '
                    'Java: ${b.javaHeapMb.toStringAsFixed(1)} · '
                    'Code: ${b.codeMb.toStringAsFixed(1)} · '
                    'Other: ${b.privateOtherMb.toStringAsFixed(1)}',
                    style: TextStyle(color: c.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

Future<String?> showMobileCustomDnsDialog(
  BuildContext context, {
  String initialDns = '',
}) {
  return showV2Dialog<String>(
    context: context,
    builder: (_) => _MobileCustomDnsDialog(initialDns: initialDns),
  );
}

class _MobileCustomDnsDialog extends StatefulWidget {
  const _MobileCustomDnsDialog({required this.initialDns});

  final String initialDns;

  @override
  State<_MobileCustomDnsDialog> createState() => _MobileCustomDnsDialogState();
}

class _MobileCustomDnsDialogState extends State<_MobileCustomDnsDialog> {
  late final TextEditingController _ctrl;
  bool _showError = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialDns);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final normalized = normalizeCustomVpnDnsList(_ctrl.text);
    if (normalized == null) {
      setState(() => _showError = true);
      return;
    }
    Navigator.of(context).pop(normalized);
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final valid = normalizeCustomVpnDnsList(_ctrl.text) != null;
    return V2DialogContainer(
      title: S.mobVpnDnsCustomTitle,
      subtitle: S.mobVpnDnsCustomSub,
      actions: Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: S.cancelButton,
              style: V2PillStyle.outline,
              height: 48,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          const SizedBox(width: V2Spacing.sm),
          Expanded(
            child: V2PillButton(
              text: S.save,
              icon: Icons.check_rounded,
              style: V2PillStyle.contrast,
              height: 48,
              onPressed: _submit,
            ),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          V2TextField(
            controller: _ctrl,
            hint: S.mobVpnDnsCustomHint,
            isError: _showError && !valid,
            keyboardType: TextInputType.text,
            onChanged: (_) {
              if (_showError) setState(() {});
            },
          ),
          if (_showError && !valid) ...[
            const SizedBox(height: V2Spacing.xs),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                S.mobVpnDnsCustomInvalid,
                style: TextStyle(
                  color: c.error,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
