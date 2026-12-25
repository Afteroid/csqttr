// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_locale.dart';
import '../../models/profile_group.dart';
import '../../models/server_profile.dart';
import '../../service/connect.dart';
import '../../service/db.dart';
import '../../service/import.dart';
import '../../service/subscription.dart';
import '../../service/subscription_manager.dart';
import '../../service/worker_limits.dart';
import '../widgets/v2_animations.dart';
import '../widgets/v2_buttons.dart';
import '../widgets/v2_power_slider.dart';
import '../widgets/v2_text_field.dart';
import '../widgets/v2_tokens.dart';
import 'mobile_settings_dialogs.dart';
import 'v2_dialog_container.dart';

/// Выпадающее меню добавления профиля в правом верхнем углу (1-to-1 с `V2AddProfileMenu`).
class V2AddProfileMenuOverlay extends StatelessWidget {
  const V2AddProfileMenuOverlay({
    super.key,
    required this.visible,
    required this.onDismiss,
    required this.onManual,
    required this.onFromClipboard,
    required this.onFromSubscription,
  });

  final bool visible;
  final VoidCallback onDismiss;
  final VoidCallback onManual;
  final VoidCallback onFromClipboard;
  final VoidCallback onFromSubscription;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);

    return IgnorePointer(
      ignoring: !visible,
      child: ExcludeSemantics(
        excluding: !visible,
        child: Stack(
          children: [
            AnimatedOpacity(
              duration: V2Animations.menuDuration,
              curve: visible ? V2Animations.enterCurve : V2Animations.exitCurve,
              opacity: visible ? 1.0 : 0.0,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onDismiss,
                child: const SizedBox.expand(),
              ),
            ),
            Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.only(
                  top: V2Sizes.topBarHeight + 6,
                  right: 0,
                ),
                child: V2Animations.popupTransition(
                  visible: visible,
                  alignment: Alignment.topRight,
                  child: Material(
                    color: c.bottomSurface,
                    elevation: 18,
                    borderRadius: BorderRadius.circular(20),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 280,
                        maxWidth: 320,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _AddMenuItem(
                              icon: Icons.edit_rounded,
                              title: S.addManually,
                              subtitle: S.mobAddManuallySub,
                              onTap: () {
                                onDismiss();
                                onManual();
                              },
                            ),
                            const SizedBox(height: 4),
                            _AddMenuItem(
                              icon: Icons.content_paste_rounded,
                              title: S.mobFromClipboard,
                              subtitle: S.mobAddFromClipboardSub,
                              onTap: () {
                                onDismiss();
                                onFromClipboard();
                              },
                            ),
                            const SizedBox(height: 4),
                            _AddMenuItem(
                              icon: Icons.cloud_download_rounded,
                              title: S.addFromSubscription,
                              subtitle: S.mobAddSubscriptionSub,
                              onTap: () {
                                onDismiss();
                                onFromSubscription();
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddMenuItem extends StatelessWidget {
  const _AddMenuItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        splashColor: Colors.transparent,
        highlightColor: Colors.white.withValues(alpha: 0.05),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: c.surfaceElevated,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 18, color: c.textPrimary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showMobileEditProfileModal(
  BuildContext context, {
  ServerProfile? profile,
}) {
  return showV2Dialog<void>(
    context: context,
    builder: (_) => _MobileEditProfileDialog(profile: profile),
  );
}

class _MobileEditProfileDialog extends StatefulWidget {
  const _MobileEditProfileDialog({this.profile});

  final ServerProfile? profile;

  @override
  State<_MobileEditProfileDialog> createState() =>
      _MobileEditProfileDialogState();
}

class _MobileEditProfileDialogState extends State<_MobileEditProfileDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _ipCtrl;
  late final TextEditingController _portCtrl;
  late final TextEditingController _passCtrl;
  late int _power;
  bool _passwordVisible = false;
  bool _peerError = false;
  bool _portError = false;
  bool _passError = false;
  bool _saving = false;

  bool get _isNew => widget.profile == null;

  @override
  void initState() {
    super.initState();
    final p = widget.profile;
    _nameCtrl = TextEditingController(
      text: p != null ? profileNodeName(p) : '',
    );
    _ipCtrl = TextEditingController(text: p?.ip ?? '');
    _portCtrl = TextEditingController(
      text: p?.port != null ? '${p!.port}' : '46000',
    );
    _passCtrl = TextEditingController(text: p?.password ?? '');
    _power = WorkerLimits.normalizeCount(p?.power);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _ipCtrl.dispose();
    _portCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final ip = _ipCtrl.text.trim();
    final port = int.tryParse(_portCtrl.text.trim());
    final pass = _passCtrl.text.trim();

    setState(() {
      _peerError = ip.isEmpty;
      _portError = !ImportService.isValidPort(port);
      _passError = pass.isEmpty;
    });
    if (_peerError || _portError || _passError) return;

    setState(() => _saving = true);

    final profile = widget.profile ?? ServerProfile();
    profile.name = name.isNotEmpty ? name : ip;
    profile.ip = ip;
    profile.port = port;
    profile.password = pass;
    profile.power = _power;

    await DbService.saveProfile(profile);
    if (_isNew) {
      await DbService.updateSettings((s) => s..activeProfileId = profile.id);
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final p = widget.profile;
    if (p == null) return;
    if (ConnectService().state != ConnectState.disconnected) {
      showMobileToast(context, S.mobStopTunnelFirst, isError: true);
      return;
    }
    final confirmed = await showV2Dialog<bool>(
      context: context,
      builder: (ctx) => V2DialogContainer(
        title: S.mobDeleteProfileConfirmTitle,
        subtitle: S.mobDeleteProfileConfirmBody(profileNodeName(p)),
        icon: Icons.delete_rounded,
        child: const SizedBox.shrink(),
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
                text: S.delete,
                style: V2PillStyle.contrast,
                height: 50,
                onPressed: () => Navigator.of(ctx).pop(true),
              ),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await DbService.deleteProfile(p.id);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _copyLink() async {
    final ip = _ipCtrl.text.trim();
    final port = int.tryParse(_portCtrl.text.trim());
    final pass = _passCtrl.text.trim();
    if (ip.isEmpty || !ImportService.isValidPort(port) || pass.isEmpty) return;
    final link =
        'csqtt://connect?v=2&host=${Uri.encodeComponent(ip)}'
        '&peer=$port&password=${Uri.encodeComponent(pass)}&power=$_power';
    await Clipboard.setData(ClipboardData(text: link));
    if (mounted) showMobileToast(context, S.copied);
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final limit = widget.profile?.threadsLimit;
    final hasSub =
        widget.profile?.subscriptionUrl != null &&
        widget.profile!.subscriptionUrl!.isNotEmpty;

    return V2DialogContainer(
      title: _isNew ? S.mobNewProfileTitle : S.mobEditProfileTitle,
      subtitle: _isNew
          ? S.mobEditProfileSubtitle
          : hasSub
          ? S.mobEditProfileSubNode
          : S.mobEditProfileOwnerSub,
      headerTrailing: _isNew
          ? null
          : V2CircleIconButton(icon: Icons.copy_rounded, onPressed: _copyLink),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          V2TextField(controller: _nameCtrl, hint: S.profileNameHint),
          const SizedBox(height: V2Spacing.md),
          Row(
            children: [
              Expanded(
                child: V2TextField(
                  controller: _ipCtrl,
                  hint: S.ipHint,
                  isError: _peerError,
                  onChanged: (_) {
                    if (_peerError) setState(() => _peerError = false);
                  },
                ),
              ),
              const SizedBox(width: V2Spacing.md),
              Expanded(
                flex: 0,
                child: SizedBox(
                  width: 112,
                  child: V2TextField(
                    controller: _portCtrl,
                    hint: S.port,
                    isError: _portError,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (_) {
                      if (_portError) setState(() => _portError = false);
                    },
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: V2Spacing.md),
          V2TextField(
            controller: _passCtrl,
            hint: S.passwordHint,
            isError: _passError,
            obscureText: !_passwordVisible,
            trailing: const SizedBox.shrink(),
            onChanged: (_) {
              if (_passError) setState(() => _passError = false);
            },
          ),
          const SizedBox(height: V2Spacing.xs),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _passwordVisible = !_passwordVisible),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(
                    _passwordVisible
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 18,
                    color: c.textMuted,
                  ),
                  const SizedBox(width: V2Spacing.sm),
                  Text(
                    _passwordVisible ? S.mobHidePassword : S.mobShowPassword,
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: V2Spacing.md),
          V2PowerSlider(
            value: _power,
            maxLimit: limit,
            onChanged: (v) => setState(() => _power = v),
            onInfo: () => showMobileTextInfoDialog(
              context,
              title: S.mobPowerInfoTitle,
              body: S.mobPowerInfoBody,
            ),
          ),
        ],
      ),
      actions: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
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
                  loading: _saving,
                  height: 50,
                  onPressed: _save,
                ),
              ),
            ],
          ),
          if (!_isNew) ...[
            const SizedBox(height: V2Spacing.xs),
            V2PillButton(
              text: S.mobDeleteProfile,
              icon: Icons.delete_rounded,
              style: V2PillStyle.danger,
              height: 50,
              onPressed: _delete,
            ),
          ],
        ],
      ),
    );
  }
}

Future<void> showMobileSubscriptionImportModal(BuildContext context) {
  return showV2Dialog<void>(
    context: context,
    builder: (_) => const _MobileSubscriptionImportDialog(),
  );
}

class _MobileSubscriptionImportDialog extends StatefulWidget {
  const _MobileSubscriptionImportDialog();

  @override
  State<_MobileSubscriptionImportDialog> createState() =>
      _MobileSubscriptionImportDialogState();
}

class _MobileSubscriptionImportDialogState
    extends State<_MobileSubscriptionImportDialog> {
  final _urlCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _titleCtrl.dispose();
    super.dispose();
  }

  Future<void> _pasteOrImport() async {
    if (_urlCtrl.text.trim().isEmpty) {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final clip = data?.text?.trim() ?? '';
      if (clip.isEmpty) {
        if (mounted) showMobileToast(context, S.emptyClipboard, isError: true);
        return;
      }
      setState(() {
        _urlCtrl.text = clip.replaceAll(RegExp(r'\s+'), '');
        _error = null;
      });
      return;
    }
    await _import();
  }

  Future<void> _import() async {
    final url = _urlCtrl.text.trim();
    final title = _titleCtrl.text.trim();
    if (url.isEmpty) {
      setState(() => _error = S.subscriptionInvalidUrl);
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    final result = await SubscriptionService.importSubscription(
      url,
      customTitle: title.isNotEmpty ? title : null,
    );
    if (!mounted) return;

    if (!result.success) {
      setState(() {
        _loading = false;
        _error = result.errorMessage ?? S.subscriptionFetchFailed;
      });
      return;
    }

    await SubscriptionManager.instance.saveMeta(
      SubscriptionMeta(
        url: url,
        title: title.isNotEmpty ? title : result.title,
        autoUpdateMinutes: 0,
        lastUpdated: DateTime.now(),
        lastAttempt: DateTime.now(),
      ),
    );

    if (mounted) {
      Navigator.of(context).pop();
      showMobileToast(
        context,
        '${S.subscriptionImportedCount(result.importedCount)} • '
        '${S.subscriptionUpdatedCount(result.updatedCount)}',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return V2DialogContainer(
      title: S.subscriptionImportTitle,
      subtitle: S.subscriptionImportHint,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: V2TextField(
                  controller: _urlCtrl,
                  hint: 'https://example.com/sub',
                  isError: _error != null,
                  keyboardType: TextInputType.url,
                  onChanged: (_) => setState(() => _error = null),
                ),
              ),
              const SizedBox(width: 10),
              V2SquareIconButton(
                icon: Icons.link_rounded,
                backgroundColor: c.field,
                iconColor: _urlCtrl.text.trim().isNotEmpty
                    ? c.textPrimary
                    : c.textMuted,
                onPressed: _pasteOrImport,
              ),
            ],
          ),
          const SizedBox(height: V2Spacing.md),
          V2TextField(controller: _titleCtrl, hint: S.subscriptionNameLabel),
          if (_error != null) ...[
            const SizedBox(height: V2Spacing.xs),
            Text(
              _error!,
              style: TextStyle(
                color: c.error,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
      actions: Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: S.cancelButton,
              style: V2PillStyle.outline,
              enabled: !_loading,
              height: 50,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          const SizedBox(width: V2Spacing.sm),
          Expanded(
            child: V2PillButton(
              text: S.importButton,
              style: V2PillStyle.contrast,
              loading: _loading,
              height: 50,
              onPressed: _import,
            ),
          ),
        ],
      ),
    );
  }
}
