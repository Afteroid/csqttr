// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_locale.dart';
import '../../models/profile_group.dart';
import '../../models/server_profile.dart';
import '../../service/connect.dart';
import '../../service/db.dart';
import '../../service/subscription_manager.dart';
import '../widgets/v2_buttons.dart';
import '../widgets/v2_card.dart';
import '../widgets/v2_setting_row.dart';
import '../widgets/v2_text_field.dart';
import '../widgets/v2_tokens.dart';
import 'v2_dialog_container.dart';

class MobileProfilePickerMenu extends StatefulWidget {
  const MobileProfilePickerMenu({
    super.key,
    required this.profiles,
    required this.activeProfileId,
    required this.tunnelBusy,
    required this.maxHeight,
    required this.onDismiss,
    required this.onEditProfile,
  });

  final List<ServerProfile> profiles;
  final int? activeProfileId;
  final bool tunnelBusy;
  final double maxHeight;
  final VoidCallback onDismiss;
  final ValueChanged<ServerProfile> onEditProfile;

  @override
  State<MobileProfilePickerMenu> createState() =>
      _MobileProfilePickerMenuState();
}

class _MobileProfilePickerMenuState extends State<MobileProfilePickerMenu> {
  final Set<String> _collapsedGroups = {};
  final Set<String> _refreshingUrls = {};

  Future<void> _selectProfile(ServerProfile profile) async {
    if (profile.id == widget.activeProfileId) {
      widget.onDismiss();
      return;
    }
    if (widget.tunnelBusy) {
      showMobileToast(context, S.mobStopTunnelFirst, isError: true);
      return;
    }
    await DbService.updateSettings((s) => s..activeProfileId = profile.id);
    if (mounted) widget.onDismiss();
  }

  Future<void> _refreshSubscription(ProfileGroup group) async {
    if (widget.tunnelBusy) {
      showMobileToast(context, S.mobStopTunnelFirst, isError: true);
      return;
    }
    final url = group.subscriptionUrl;
    if (url == null || url.isEmpty || _refreshingUrls.contains(url)) return;
    setState(() => _refreshingUrls.add(url));
    try {
      final result = await SubscriptionManager.instance.updateSubscription(url);
      if (!mounted) return;
      if (result.success) {
        showMobileToast(
          context,
          '${S.subscriptionImportedCount(result.importedCount)} • '
          '${S.subscriptionUpdatedCount(result.updatedCount)}',
        );
      } else {
        showMobileToast(
          context,
          result.errorMessage ?? S.subscriptionFetchFailed,
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _refreshingUrls.remove(url));
    }
  }

  Future<void> _confirmDeleteSubscription(ProfileGroup group) async {
    final confirmed = await showV2Dialog<bool>(
      context: context,
      builder: (ctx) => V2DialogContainer(
        title: S.subscriptionDeleteTitle,
        subtitle: S.subscriptionDeleteConfirm(group.title),
        icon: Icons.delete_rounded,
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
        child: const SizedBox.shrink(),
      ),
    );
    if (confirmed != true || !mounted) return;
    if (widget.tunnelBusy) {
      showMobileToast(context, S.mobStopTunnelFirst, isError: true);
      return;
    }
    final url = group.subscriptionUrl;
    if (url != null && url.isNotEmpty) {
      await SubscriptionManager.instance.deleteSubscription(
        url: url,
        profiles: group.profiles,
      );
    } else {
      for (final p in group.profiles) {
        await DbService.deleteProfile(p.id);
      }
    }
    if (mounted) {
      showMobileToast(context, S.subscriptionDeleted(group.title));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final groups = buildProfileGroups(widget.profiles);

    if (groups.isEmpty) {
      return V2Card(
        color: c.bottomSurface,
        borderRadius: V2Radii.dialog,
        padding: const EdgeInsets.symmetric(
          horizontal: V2Spacing.md,
          vertical: V2Spacing.lg,
        ),
        child: Text(
          S.mobProfilesEmptyHint,
          textAlign: TextAlign.center,
          style: TextStyle(color: c.textMuted, fontSize: 13),
        ),
      );
    }

    final subscriptionGroups = groups.where((g) => g.showHeader).toList();
    final standaloneProfiles = groups
        .where((g) => !g.showHeader)
        .expand((g) => g.profiles)
        .toList();

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: widget.maxHeight),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < subscriptionGroups.length; i++) ...[
              if (i > 0) const SizedBox(height: V2Spacing.sm),
              _buildSubscriptionCard(subscriptionGroups[i]),
            ],
            if (standaloneProfiles.isNotEmpty) ...[
              if (subscriptionGroups.isNotEmpty)
                const SizedBox(height: V2Spacing.sm),
              V2Card(
                color: c.bottomSurface,
                borderRadius: V2Radii.row,
                padding: EdgeInsets.zero,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(V2Radii.row),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < standaloneProfiles.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            thickness: 1,
                            color: c.outline.withValues(alpha: 0.45),
                          ),
                        _ProfilePickerRow(
                          name: profileNodeName(standaloneProfiles[i]),
                          selected:
                              standaloneProfiles[i].id ==
                              widget.activeProfileId,
                          indent: false,
                          onSelect: () => _selectProfile(standaloneProfiles[i]),
                          onEdit: () {
                            widget.onDismiss();
                            widget.onEditProfile(standaloneProfiles[i]);
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSubscriptionCard(ProfileGroup group) {
    final c = V2ThemeScope.of(context);
    final key = group.subscriptionUrl ?? group.title;
    final expanded = !_collapsedGroups.contains(key);
    final refreshing =
        group.subscriptionUrl != null &&
        _refreshingUrls.contains(group.subscriptionUrl);

    return V2Card(
      color: c.bottomSurface,
      borderRadius: V2Radii.row,
      padding: EdgeInsets.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () {
              setState(() {
                if (expanded) {
                  _collapsedGroups.add(key);
                } else {
                  _collapsedGroups.remove(key);
                }
              });
            },
            borderRadius: BorderRadius.circular(V2Radii.row),
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
                    child: Icon(
                      Icons.cloud_download_rounded,
                      size: 19,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          group.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          S.mobSubsNodesCount(group.profiles.length),
                          maxLines: 1,
                          style: TextStyle(color: c.textMuted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  if (group.subscriptionUrl != null) ...[
                    if (refreshing)
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: c.surfaceElevated.withValues(alpha: 0.55),
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: c.textSecondary,
                          ),
                        ),
                      )
                    else
                      _PickerCircleButton(
                        icon: Icons.refresh_rounded,
                        onTap: () => _refreshSubscription(group),
                      ),
                    const SizedBox(width: 6),
                  ],
                  _PickerCircleButton(
                    icon: Icons.edit_rounded,
                    onTap: () {
                      widget.onDismiss();
                      showMobileSubscriptionDetailsModal(context, group);
                    },
                  ),
                  const SizedBox(width: 6),
                  _PickerCircleButton(
                    icon: Icons.delete_outline_rounded,
                    tint: c.error.withValues(alpha: 0.85),
                    backgroundColor: c.error.withValues(alpha: 0.12),
                    onTap: () => _confirmDeleteSubscription(group),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: c.surfaceElevated.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: AnimatedRotation(
                      turns: expanded ? 0.5 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: c.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 160),
            crossFadeState: expanded
                ? CrossFadeState.showFirst
                : CrossFadeState.showSecond,
            firstChild: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Divider(
                  height: 1,
                  thickness: 1,
                  color: c.outline.withValues(alpha: 0.45),
                ),
                for (var i = 0; i < group.profiles.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: c.outline.withValues(alpha: 0.35),
                    ),
                  _ProfilePickerRow(
                    name: profileNodeName(group.profiles[i]),
                    selected: group.profiles[i].id == widget.activeProfileId,
                    indent: true,
                    onSelect: () => _selectProfile(group.profiles[i]),
                    onEdit: () {
                      widget.onDismiss();
                      widget.onEditProfile(group.profiles[i]);
                    },
                  ),
                ],
              ],
            ),
            secondChild: const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _PickerCircleButton extends StatelessWidget {
  const _PickerCircleButton({
    required this.icon,
    required this.onTap,
    this.tint,
    this.backgroundColor,
  });

  final IconData icon;
  final VoidCallback onTap;
  final Color? tint;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: backgroundColor ?? c.surfaceElevated.withValues(alpha: 0.55),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: 16, color: tint ?? c.textSecondary),
      ),
    );
  }
}

class _ProfilePickerRow extends StatelessWidget {
  const _ProfilePickerRow({
    required this.name,
    required this.selected,
    required this.indent,
    required this.onSelect,
    required this.onEdit,
  });

  final String name;
  final bool selected;
  final bool indent;
  final VoidCallback onSelect;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return InkWell(
      onTap: onSelect,
      onLongPress: onEdit,
      splashColor: Colors.transparent,
      highlightColor: Colors.white.withValues(alpha: 0.05),
      child: Container(
        height: 50,
        padding: EdgeInsets.fromLTRB(indent ? 24 : 18, 0, 14, 0),
        color: selected
            ? c.textPrimary.withValues(alpha: 0.06)
            : Colors.transparent,
        child: Row(
          children: [
            Icon(
              Icons.speed_rounded,
              size: 18,
              color: selected ? c.textPrimary : c.textSecondary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? c.textPrimary : c.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (selected) ...[
              Icon(Icons.check_rounded, size: 16, color: c.textPrimary),
              const SizedBox(width: 6),
            ],
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onEdit,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  Icons.edit_rounded,
                  size: 18,
                  color: c.textPrimary.withValues(alpha: 0.85),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showMobileSubscriptionDetailsModal(
  BuildContext context,
  ProfileGroup group,
) {
  return showV2Dialog<void>(
    context: context,
    builder: (_) => _MobileSubscriptionDetailsDialog(group: group),
  );
}

class _MobileSubscriptionDetailsDialog extends StatefulWidget {
  const _MobileSubscriptionDetailsDialog({required this.group});

  final ProfileGroup group;

  @override
  State<_MobileSubscriptionDetailsDialog> createState() =>
      _MobileSubscriptionDetailsDialogState();
}

class _MobileSubscriptionDetailsDialogState
    extends State<_MobileSubscriptionDetailsDialog> {
  static const List<int> _intervals = [0, 30, 60, 120, 360, 720, 1440];

  late final TextEditingController _nameCtrl;
  late final TextEditingController _urlCtrl;
  int _intervalMinutes = 0;
  DateTime? _lastUpdated;
  bool _busy = false;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    final url = widget.group.subscriptionUrl ?? '';
    final meta = SubscriptionManager.instance.getMeta(
      url,
      defaultTitle: widget.group.title,
    );
    _nameCtrl = TextEditingController(
      text: meta.title.isNotEmpty ? meta.title : widget.group.title,
    );
    _urlCtrl = TextEditingController(text: url);
    _intervalMinutes = meta.autoUpdateMinutes;
    _lastUpdated = meta.lastUpdated;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final newTitle = _nameCtrl.text.trim();
    if (newTitle.isEmpty) {
      showMobileToast(context, S.subscriptionNameRequired, isError: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final oldUrl = widget.group.subscriptionUrl ?? '';
      final newUrl = _urlCtrl.text.trim();
      var effectiveUrl = oldUrl;

      if (oldUrl.isNotEmpty && newUrl.isNotEmpty && newUrl != oldUrl) {
        await SubscriptionManager.instance.changeUrl(
          oldUrl: oldUrl,
          newUrl: newUrl,
          profiles: widget.group.profiles,
        );
        effectiveUrl = newUrl;
      }
      if (newTitle != widget.group.title) {
        await SubscriptionManager.instance.renameSubscription(
          url: effectiveUrl,
          oldTitle: widget.group.title,
          newTitle: newTitle,
          profiles: widget.group.profiles,
        );
      }
      if (effectiveUrl.isNotEmpty) {
        final meta = SubscriptionManager.instance.getMeta(
          effectiveUrl,
          defaultTitle: newTitle,
        );
        meta.autoUpdateMinutes = _intervalMinutes;
        await SubscriptionManager.instance.saveMeta(meta);
      }
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh() async {
    if (ConnectService().state != ConnectState.disconnected) {
      showMobileToast(context, S.mobStopTunnelFirst, isError: true);
      return;
    }
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) return;
    setState(() => _busy = true);
    try {
      final result = await SubscriptionManager.instance.updateSubscription(url);
      if (!mounted) return;
      if (result.success) {
        setState(() => _lastUpdated = DateTime.now());
        showMobileToast(
          context,
          '${S.subscriptionImportedCount(result.importedCount)} • '
          '${S.subscriptionUpdatedCount(result.updatedCount)}',
        );
      } else {
        showMobileToast(
          context,
          result.errorMessage ?? S.subscriptionFetchFailed,
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    if (ConnectService().state != ConnectState.disconnected) {
      showMobileToast(context, S.mobStopTunnelFirst, isError: true);
      return;
    }
    final confirmed = await showV2Dialog<bool>(
      context: context,
      builder: (ctx) => V2DialogContainer(
        title: S.subscriptionDeleteTitle,
        subtitle: S.subscriptionDeleteBody(widget.group.profiles.length),
        icon: Icons.delete_rounded,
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
        child: const SizedBox.shrink(),
      ),
    );
    if (confirmed != true || !mounted) return;

    final url = widget.group.subscriptionUrl;
    if (url != null && url.isNotEmpty) {
      await SubscriptionManager.instance.deleteSubscription(
        url: url,
        profiles: widget.group.profiles,
      );
    } else {
      for (final p in widget.group.profiles) {
        await DbService.deleteProfile(p.id);
      }
    }
    if (mounted) {
      Navigator.of(context).pop();
      showMobileToast(context, S.subscriptionDeleted(widget.group.title));
    }
  }

  String _formatUpdated(DateTime? dt) {
    if (dt == null) return S.neverUpdated;
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return S.updatedJustNow;
    if (diff.inMinutes < 60) return S.updatedMinutesAgo(diff.inMinutes);
    return S.updatedHoursAgo(diff.inHours);
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return V2DialogContainer(
      title: S.subscriptionDetailsTitle,
      subtitle: S.subscriptionSettings,
      actions: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: V2PillButton(
                  text: S.refreshButton,
                  icon: Icons.refresh_rounded,
                  style: V2PillStyle.outline,
                  enabled: !_busy && widget.group.subscriptionUrl != null,
                  height: 50,
                  onPressed: _refresh,
                ),
              ),
              const SizedBox(width: V2Spacing.sm),
              Expanded(
                child: V2PillButton(
                  text: S.delete,
                  icon: Icons.delete_rounded,
                  style: V2PillStyle.danger,
                  enabled: !_busy,
                  height: 50,
                  onPressed: _delete,
                ),
              ),
            ],
          ),
          const SizedBox(height: V2Spacing.xs),
          V2PillButton(
            text: S.save,
            style: V2PillStyle.contrast,
            loading: _busy,
            height: 50,
            onPressed: _save,
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          V2TextField(
            controller: _nameCtrl,
            hint: S.subscriptionNameLabel,
            enabled: !_busy,
          ),
          const SizedBox(height: V2Spacing.md),
          V2TextField(
            controller: _urlCtrl,
            hint: 'https://example.com/sub',
            enabled: !_busy && widget.group.subscriptionUrl != null,
            trailing: V2SquareIconButton(
              icon: _copied ? Icons.check_rounded : Icons.copy_rounded,
              size: 38,
              iconSize: 18,
              backgroundColor: Colors.transparent,
              iconColor: c.textPrimary,
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: _urlCtrl.text.trim()),
                );
                if (!context.mounted) return;
                setState(() => _copied = true);
                showMobileToast(context, S.copied);
              },
            ),
          ),
          const SizedBox(height: V2Spacing.md),
          V2DropdownSetting(
            title: S.autoUpdateSection,
            value: '$_intervalMinutes',
            options: _intervals.map((e) => '$e').toList(),
            optionLabel: (v) =>
                S.subscriptionIntervalLabel(int.tryParse(v) ?? 0),
            enabled: !_busy && widget.group.subscriptionUrl != null,
            onSelected: (v) {
              setState(() => _intervalMinutes = int.tryParse(v) ?? 0);
            },
          ),
          const SizedBox(height: V2Spacing.sm),
          Text(
            '${S.serversCount(widget.group.profiles.length)} • '
            '${S.updatedAt(_formatUpdated(_lastUpdated))}',
            style: TextStyle(color: c.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
