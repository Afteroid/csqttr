// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_locale.dart';
import '../../models/app_settings.dart';
import '../../service/android_vpn.dart';
import '../../service/app_routing_presets.dart';
import '../../service/connect.dart';
import '../../service/db.dart';
import '../widgets/v2_buttons.dart';
import '../widgets/v2_card.dart';
import '../widgets/v2_setting_row.dart';
import '../widgets/v2_text_field.dart';
import '../widgets/v2_tokens.dart';
import 'v2_dialog_container.dart';

Future<void> showMobileAppsRoutingDialog(
  BuildContext context,
  AppSettings settings,
) {
  return showV2Dialog<void>(
    context: context,
    builder: (_) => _MobileAppsRoutingDialog(settings: settings),
  );
}

class _MobileAppsRoutingDialog extends StatefulWidget {
  const _MobileAppsRoutingDialog({required this.settings});

  final AppSettings settings;

  @override
  State<_MobileAppsRoutingDialog> createState() =>
      _MobileAppsRoutingDialogState();
}

class _MobileAppsRoutingDialogState extends State<_MobileAppsRoutingDialog> {
  final _searchCtrl = TextEditingController();
  late bool _isWhitelist;
  late bool _showSystem;
  late Set<String> _blacklist;
  late Set<String> _whitelist;
  List<InstalledAppInfo> _apps = const [];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _isWhitelist = widget.settings.zAppWhitelist;
    _showSystem = widget.settings.zShowSystemApps;
    _blacklist = widget.settings.zExcludedApps
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    _whitelist = widget.settings.zWhitelistApps
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    final cache = InstalledAppsCache.instance;
    cache.addListener(_onAppsCacheChanged);
    if (cache.hasCache) {
      _apps = cache.cachedApps;
      _loading = false;
    }
    unawaited(_loadApps());
  }

  @override
  void dispose() {
    InstalledAppsCache.instance.removeListener(_onAppsCacheChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onAppsCacheChanged() {
    final cached = InstalledAppsCache.instance.cachedApps;
    if (mounted && cached.isNotEmpty) {
      setState(() {
        _apps = cached;
        _loading = false;
      });
    }
  }

  Future<void> _loadApps() async {
    try {
      final apps = await InstalledAppsCache.instance.ensureLoaded();
      if (mounted) {
        setState(() {
          _apps = apps;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Set<String> get _currentSelection => _isWhitelist ? _whitelist : _blacklist;

  bool get _ruPresetEnabled {
    final ru = AppRoutingPresets.direct;
    return ru.every(_blacklist.contains);
  }

  void _setRuPreset(bool enabled) {
    setState(() {
      if (enabled) {
        _blacklist.addAll(AppRoutingPresets.direct);
        _isWhitelist = false;
      } else {
        _blacklist.removeAll(AppRoutingPresets.direct);
      }
    });
  }

  void _toggleApp(String pkg) {
    setState(() {
      final target = _currentSelection;
      if (!target.add(pkg)) target.remove(pkg);
    });
  }

  void _toggleAllVisible(List<InstalledAppInfo> visible) {
    final allSelected =
        visible.isNotEmpty &&
        visible.every((a) => _currentSelection.contains(a.packageName));
    setState(() {
      final target = _currentSelection;
      if (allSelected) {
        for (final a in visible) {
          target.remove(a.packageName);
        }
      } else {
        for (final a in visible) {
          target.add(a.packageName);
        }
      }
    });
  }

  Future<void> _save() async {
    await DbService.updateSettings((s) {
      s.zAppWhitelist = _isWhitelist;
      s.zShowSystemApps = _showSystem;
      s.zExcludedApps = (_blacklist.toList()..sort()).join(',');
      s.zWhitelistApps = (_whitelist.toList()..sort()).join(',');
      return s;
    });
    await ConnectService().reloadAndroidRouting();
    if (!mounted) return;
    Navigator.of(context).pop();
    showMobileToast(context, S.mobRoutingSaved);
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final q = _query.trim().toLowerCase();
    final selected = _currentSelection;
    final filtered =
        _apps.where((app) {
          if (!_showSystem &&
              app.isSystem &&
              !selected.contains(app.packageName)) {
            return false;
          }
          if (q.isEmpty) return true;
          return app.name.toLowerCase().contains(q) ||
              app.packageName.toLowerCase().contains(q);
        }).toList()..sort((a, b) {
          final aSel = selected.contains(a.packageName) ? 0 : 1;
          final bSel = selected.contains(b.packageName) ? 0 : 1;
          if (aSel != bSel) return aSel.compareTo(bSel);
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });

    final allVisibleSelected =
        filtered.isNotEmpty &&
        filtered.every((a) => selected.contains(a.packageName));

    final pinnedTop = <Widget>[
      Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: S.mobRoutingModeBlacklist,
              style: !_isWhitelist ? V2PillStyle.contrast : V2PillStyle.outline,
              height: 40,
              fontSize: 12,
              horizontalPadding: 6,
              onPressed: () => setState(() => _isWhitelist = false),
            ),
          ),
          const SizedBox(width: V2Spacing.sm),
          Expanded(
            child: V2PillButton(
              text: S.mobRoutingModeWhitelist,
              style: _isWhitelist ? V2PillStyle.contrast : V2PillStyle.outline,
              height: 40,
              fontSize: 12,
              horizontalPadding: 6,
              onPressed: () => setState(() => _isWhitelist = true),
            ),
          ),
        ],
      ),
      const SizedBox(height: V2Spacing.sm),
      V2TextField(
        controller: _searchCtrl,
        hint: S.mobRoutingSearchApps,
        leading: Icon(Icons.search_rounded, size: 20, color: c.textMuted),
        trailing: _query.isNotEmpty
            ? IconButton(
                onPressed: () {
                  _searchCtrl.clear();
                  setState(() => _query = '');
                },
                icon: Icon(Icons.clear_rounded, size: 18, color: c.textMuted),
              )
            : null,
        onChanged: (v) => setState(() => _query = v),
      ),
      const SizedBox(height: V2Spacing.sm),
      V2Card(
        onTap: () => _setRuPreset(!_ruPresetEnabled),
        color: c.field,
        borderRadius: V2Radii.row,
        padding: const EdgeInsets.symmetric(
          horizontal: V2Spacing.md,
          vertical: V2Spacing.sm,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    S.mobRoutingExcludeRuApps,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _ruPresetEnabled
                        ? S.mobRoutingExcludeRuAppsCount(
                            AppRoutingPresets.direct.length,
                          )
                        : S.mobRoutingExcludeRuAppsSub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.textMuted, fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(width: V2Spacing.sm),
            V2Switch(checked: _ruPresetEnabled, onChanged: _setRuPreset),
          ],
        ),
      ),
      const SizedBox(height: V2Spacing.xs),
      Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: _showSystem
                  ? S.mobRoutingSystemShown
                  : S.mobRoutingSystemHidden,
              style: _showSystem ? V2PillStyle.contrast : V2PillStyle.outline,
              height: 32,
              fontSize: 12,
              horizontalPadding: 10,
              onPressed: () => setState(() => _showSystem = !_showSystem),
            ),
          ),
          const SizedBox(width: V2Spacing.sm),
          Expanded(
            child: V2PillButton(
              text: allVisibleSelected
                  ? S.mobRoutingClearAllApps
                  : S.mobRoutingSelectAllApps,
              style: V2PillStyle.outline,
              height: 32,
              fontSize: 12,
              horizontalPadding: 10,
              enabled: filtered.isNotEmpty,
              onPressed: () => _toggleAllVisible(filtered),
            ),
          ),
        ],
      ),
      const SizedBox(height: V2Spacing.xs),
      Text(
        _isWhitelist
            ? S.mobRoutingSelectedInTunnel(selected.length)
            : S.mobRoutingSelectedExcluded(selected.length),
        style: TextStyle(
          color: c.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: V2Spacing.xs),
    ];

    final appsList = _loading
        ? Center(child: CircularProgressIndicator(color: c.textSecondary))
        : filtered.isEmpty
        ? Center(
            child: Text(
              S.mobRoutingNoApps,
              style: TextStyle(color: c.textMuted, fontSize: 13),
            ),
          )
        : ListView.builder(
            shrinkWrap: false,
            itemCount: filtered.length,
            itemBuilder: (context, index) {
              final app = filtered[index];
              final checked = selected.contains(app.packageName);
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: V2Card(
                  onTap: () => _toggleApp(app.packageName),
                  color: checked ? c.surfaceElevated : c.field,
                  borderRadius: V2Radii.row,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      if (app.iconBytes != null)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.memory(
                            app.iconBytes!,
                            width: 38,
                            height: 38,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          ),
                        )
                      else
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: c.bottomSurface,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.android_rounded,
                            size: 20,
                            color: c.textSecondary,
                          ),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              app.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              app.packageName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textMuted,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: checked ? c.contrast : Colors.transparent,
                          border: Border.all(
                            color: checked ? c.contrast : c.textMuted,
                            width: 1.5,
                          ),
                        ),
                        child: checked
                            ? Icon(
                                Icons.check_rounded,
                                size: 14,
                                color: c.onContrast,
                              )
                            : null,
                      ),
                    ],
                  ),
                ),
              );
            },
          );

    return V2DialogContainer(
      title: S.mobRoutingAppsTitle,
      scrollable: false,
      maxHeightFraction: 0.86,
      actions: V2PillButton(
        text: S.mobDoneAction,
        style: V2PillStyle.contrast,
        height: 48,
        onPressed: _save,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxHeight < 330) {
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...pinnedTop,
                  SizedBox(height: 180, child: appsList),
                ],
              ),
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...pinnedTop,
              Expanded(child: appsList),
            ],
          );
        },
      ),
    );
  }
}

Future<void> showMobileDomainsRoutingDialog(
  BuildContext context,
  AppSettings settings,
) {
  return showV2Dialog<void>(
    context: context,
    builder: (_) => _MobileDomainsRoutingDialog(settings: settings),
  );
}

class _MobileDomainsRoutingDialog extends StatefulWidget {
  const _MobileDomainsRoutingDialog({required this.settings});

  final AppSettings settings;

  @override
  State<_MobileDomainsRoutingDialog> createState() =>
      _MobileDomainsRoutingDialogState();
}

class _MobileDomainsRoutingDialogState
    extends State<_MobileDomainsRoutingDialog> {
  late final TextEditingController _ctrl;
  late bool _whitelist;
  late bool _templateDomains;
  late bool _excludeRu;

  static String _unquote(String value) =>
      value.trim().replaceAll(RegExp(r'''^["']+|["']+$'''), '');

  @override
  void initState() {
    super.initState();
    _whitelist = widget.settings.zDomainWhitelist;
    _templateDomains = widget.settings.zTemplateDomains;
    _excludeRu = widget.settings.zExcludeRuZones;
    _ctrl = TextEditingController(
      text: widget.settings.zDirectDomains
          .split(',')
          .map(_unquote)
          .where((e) => e.isNotEmpty)
          .join('\n'),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  List<String> _parsed() => _ctrl.text
      .split(RegExp(r'[,;\s\n\r]+'))
      // Older 2.5.x clipboard exports can leave JSON quotes around each
      // entry when pasted into the plain text editor. Treat them as wrappers
      // so they do not get written back into settings on every save.
      .map((e) => _unquote(e).toLowerCase())
      .where((e) => e.isNotEmpty && e.contains('.'))
      .toSet()
      .take(1024)
      .toList();

  Future<void> _save() async {
    final domains = _parsed().join(',');
    final enabled = _whitelist
        ? domains.isNotEmpty
        : (domains.isNotEmpty || _templateDomains || _excludeRu);

    await DbService.updateSettings((s) {
      s.zDomainRouting = enabled;
      s.zDomainWhitelist = _whitelist;
      s.zTemplateDomains = _templateDomains;
      s.zExcludeRuZones = _excludeRu;
      s.zDirectDomains = domains;
      return s;
    });

    if (!mounted) return;
    Navigator.of(context).pop();
    showMobileToast(context, S.mobRoutingSaved);
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final parsedCount = _parsed().length;

    final pinnedTop = <Widget>[
      Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: S.mobRoutingModeBlacklist,
              style: !_whitelist ? V2PillStyle.contrast : V2PillStyle.outline,
              height: 40,
              fontSize: 12,
              horizontalPadding: 6,
              onPressed: () => setState(() => _whitelist = false),
            ),
          ),
          const SizedBox(width: V2Spacing.sm),
          Expanded(
            child: V2PillButton(
              text: S.mobRoutingModeWhitelist,
              style: _whitelist ? V2PillStyle.contrast : V2PillStyle.outline,
              height: 40,
              fontSize: 12,
              horizontalPadding: 6,
              onPressed: () => setState(() => _whitelist = true),
            ),
          ),
        ],
      ),
      if (!_whitelist) ...[
        const SizedBox(height: V2Spacing.sm),
        V2SwitchSetting(
          title: S.mobRoutingReadyRuDomains,
          checked: _templateDomains,
          onChanged: (v) => setState(() => _templateDomains = v),
        ),
        const SizedBox(height: V2Spacing.xs),
        V2SwitchSetting(
          title: S.excludeRuZones,
          checked: _excludeRu,
          onChanged: (v) => setState(() => _excludeRu = v),
        ),
      ],
      const SizedBox(height: V2Spacing.sm),
    ];

    final editor = Container(
      decoration: BoxDecoration(
        color: c.field,
        borderRadius: BorderRadius.circular(V2Radii.field),
      ),
      padding: const EdgeInsets.all(14),
      child: TextField(
        controller: _ctrl,
        maxLines: null,
        expands: true,
        textAlignVertical: TextAlignVertical.top,
        // Avoid rebuilding the dialog on each keystroke. Some Samsung IMEs
        // dismiss the keyboard when the large, expanding editor is relaid out.
        cursorColor: c.contrast,
        style: TextStyle(
          color: c.textPrimary,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        decoration: InputDecoration(
          hintText: S.mobRoutingDomainsExample,
          hintStyle: TextStyle(color: c.textMuted, fontSize: 13),
          border: InputBorder.none,
          isDense: true,
        ),
      ),
    );

    return V2DialogContainer(
      title: S.mobRoutingDomainsTitle,
      scrollable: false,
      maxHeightFraction: 0.78,
      actions: Row(
        children: [
          Expanded(
            child: Text(
              S.mobRoutingParsedCount(parsedCount),
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (_ctrl.text.isNotEmpty || (!_whitelist && _templateDomains)) ...[
            V2PillButton(
              text: S.mobClearAction,
              style: V2PillStyle.outline,
              height: 36,
              horizontalPadding: 14,
              onPressed: () {
                setState(() {
                  _ctrl.clear();
                  if (!_whitelist) {
                    _templateDomains = false;
                    _excludeRu = false;
                  }
                });
              },
            ),
            const SizedBox(width: V2Spacing.sm),
          ],
          V2PillButton(
            text: S.mobDoneAction,
            style: V2PillStyle.contrast,
            height: 36,
            horizontalPadding: 14,
            onPressed: _save,
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxHeight < 280) {
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...pinnedTop,
                  SizedBox(height: 160, child: editor),
                ],
              ),
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...pinnedTop,
              Expanded(child: editor),
            ],
          );
        },
      ),
    );
  }
}

Future<void> showMobileIpsRoutingDialog(
  BuildContext context,
  AppSettings settings,
) {
  return showV2Dialog<void>(
    context: context,
    builder: (_) => _MobileIpsRoutingDialog(settings: settings),
  );
}

class _MobileIpsRoutingDialog extends StatefulWidget {
  const _MobileIpsRoutingDialog({required this.settings});

  final AppSettings settings;

  @override
  State<_MobileIpsRoutingDialog> createState() =>
      _MobileIpsRoutingDialogState();
}

class _MobileIpsRoutingDialogState extends State<_MobileIpsRoutingDialog> {
  late final TextEditingController _ctrl;
  late bool _whitelist;

  static String _unquote(String value) =>
      value.trim().replaceAll(RegExp(r'''^["']+|["']+$'''), '');

  @override
  void initState() {
    super.initState();
    _whitelist = widget.settings.zIpWhitelist;
    _ctrl = TextEditingController(
      text: widget.settings.zDirectIps
          .split(',')
          .map(_unquote)
          .where((e) => e.isNotEmpty)
          .join('\n'),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  List<String> _parsed() => _ctrl.text
      .split(RegExp(r'[,;\s\n\r]+'))
      .map(_unquote)
      .where((e) => e.isNotEmpty)
      .toSet()
      .take(1024)
      .toList();

  Future<void> _save() async {
    final ips = _parsed().join(',');

    await DbService.updateSettings((s) {
      s.zIpRouting = ips.isNotEmpty;
      s.zIpWhitelist = _whitelist;
      s.zDirectIps = ips;
      return s;
    });
    await ConnectService().reloadAndroidRouting();
    if (!mounted) return;
    Navigator.of(context).pop();
    showMobileToast(context, S.mobRoutingSaved);
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final parsedCount = _parsed().length;

    final pinnedTop = <Widget>[
      Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: S.mobRoutingModeBlacklist,
              style: !_whitelist ? V2PillStyle.contrast : V2PillStyle.outline,
              height: 40,
              fontSize: 12,
              horizontalPadding: 6,
              onPressed: () => setState(() => _whitelist = false),
            ),
          ),
          const SizedBox(width: V2Spacing.sm),
          Expanded(
            child: V2PillButton(
              text: S.mobRoutingModeWhitelist,
              style: _whitelist ? V2PillStyle.contrast : V2PillStyle.outline,
              height: 40,
              fontSize: 12,
              horizontalPadding: 6,
              onPressed: () => setState(() => _whitelist = true),
            ),
          ),
        ],
      ),
      const SizedBox(height: V2Spacing.sm),
    ];

    final editor = Container(
      decoration: BoxDecoration(
        color: c.field,
        borderRadius: BorderRadius.circular(V2Radii.field),
      ),
      padding: const EdgeInsets.all(14),
      child: TextField(
        controller: _ctrl,
        maxLines: null,
        expands: true,
        textAlignVertical: TextAlignVertical.top,
        // Keep the text field's layout stable while the IME is open.
        cursorColor: c.contrast,
        style: TextStyle(
          color: c.textPrimary,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        decoration: InputDecoration(
          hintText: S.mobRoutingIpsExample,
          hintStyle: TextStyle(color: c.textMuted, fontSize: 13),
          border: InputBorder.none,
          isDense: true,
        ),
      ),
    );

    return V2DialogContainer(
      title: S.mobRoutingIpsTitle,
      scrollable: false,
      maxHeightFraction: 0.72,
      actions: Row(
        children: [
          Expanded(
            child: Text(
              S.mobRoutingParsedCount(parsedCount),
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (_ctrl.text.isNotEmpty) ...[
            V2PillButton(
              text: S.mobClearAction,
              style: V2PillStyle.outline,
              height: 36,
              horizontalPadding: 14,
              onPressed: () => setState(() => _ctrl.clear()),
            ),
            const SizedBox(width: V2Spacing.sm),
          ],
          V2PillButton(
            text: S.mobDoneAction,
            style: V2PillStyle.contrast,
            height: 36,
            horizontalPadding: 14,
            onPressed: _save,
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxHeight < 210) {
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...pinnedTop,
                  SizedBox(height: 150, child: editor),
                ],
              ),
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...pinnedTop,
              Expanded(child: editor),
            ],
          );
        },
      ),
    );
  }
}

Future<void> showMobileRulesTransferDialog(
  BuildContext context,
  AppSettings settings,
) {
  return showV2Dialog<void>(
    context: context,
    builder: (_) => _MobileRulesTransferDialog(settings: settings),
  );
}

class _MobileRulesTransferDialog extends StatefulWidget {
  const _MobileRulesTransferDialog({required this.settings});

  final AppSettings settings;

  @override
  State<_MobileRulesTransferDialog> createState() =>
      _MobileRulesTransferDialogState();
}

class _MobileRulesTransferDialogState
    extends State<_MobileRulesTransferDialog> {
  bool _apps = true;
  bool _domains = true;
  bool _ips = true;
  bool _busy = false;

  static List<String> _splitList(String raw) => raw
      .split(RegExp(r'[,;\s\n\r]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  Future<void> _exportRules() async {
    if (!_apps && !_domains && !_ips) {
      showMobileToast(context, S.mobRoutingPickOneSection, isError: true);
      return;
    }
    final s = widget.settings;
    final root = <String, dynamic>{'version': 2};
    if (_apps) {
      root['apps'] = {
        'is_whitelist': s.zAppWhitelist,
        'active_mode': s.zAppWhitelist ? 'whitelist' : 'blacklist',
        'blacklist': _splitList(s.zExcludedApps)..sort(),
        'whitelist': _splitList(s.zWhitelistApps)..sort(),
      };
    }
    if (_domains) {
      final list = _splitList(s.zDirectDomains);
      root['domains'] = {
        'is_whitelist': s.zDomainWhitelist,
        'active_mode': s.zDomainWhitelist ? 'whitelist' : 'blacklist',
        'template_domains': s.zTemplateDomains,
        'exclude_ru_zones': s.zExcludeRuZones,
        'blacklist': s.zDomainWhitelist ? const [] : list,
        'whitelist': s.zDomainWhitelist ? list : const [],
        'direct_domains': list,
      };
    }
    if (_ips) {
      final list = _splitList(s.zDirectIps);
      root['ips'] = {
        'is_whitelist': s.zIpWhitelist,
        'active_mode': s.zIpWhitelist ? 'whitelist' : 'blacklist',
        'blacklist': s.zIpWhitelist ? const [] : list,
        'whitelist': s.zIpWhitelist ? list : const [],
        'direct_ips': list,
      };
    }
    await Clipboard.setData(
      ClipboardData(text: const JsonEncoder.withIndent('  ').convert(root)),
    );
    if (mounted) showMobileToast(context, S.mobRoutingExported);
  }

  Future<void> _importRules() async {
    if (_busy) return;
    if (!_apps && !_domains && !_ips) {
      showMobileToast(context, S.mobRoutingPickOneSection, isError: true);
      return;
    }
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim() ?? '';
    if (raw.isEmpty) {
      if (mounted) showMobileToast(context, S.emptyClipboard, isError: true);
      return;
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      if (mounted) {
        showMobileToast(context, S.mobRoutingImportInvalid, isError: true);
      }
      return;
    }
    if (decoded is! Map<String, dynamic>) {
      if (mounted) {
        showMobileToast(context, S.mobRoutingImportInvalid, isError: true);
      }
      return;
    }

    setState(() => _busy = true);
    try {
      var changed = false;
      await DbService.updateSettings((s) {
        if (_apps && decoded['apps'] is Map) {
          final apps = decoded['apps'] as Map;
          final isWhite = apps['active_mode'] != null
              ? apps['active_mode'] == 'whitelist'
              : apps['is_whitelist'] == true;
          final black =
              (apps['blacklist'] as List? ?? const [])
                  .map((e) => e.toString().trim())
                  .where((e) => e.isNotEmpty)
                  .toSet()
                  .toList()
                ..sort();
          final white =
              (apps['whitelist'] as List? ?? const [])
                  .map((e) => e.toString().trim())
                  .where((e) => e.isNotEmpty)
                  .toSet()
                  .toList()
                ..sort();
          s.zAppWhitelist = isWhite;
          s.zExcludedApps = black.join(',');
          s.zWhitelistApps = white.join(',');
          changed = true;
        }
        if (_domains && decoded['domains'] is Map) {
          final dom = decoded['domains'] as Map;
          final isWhite = dom['active_mode'] != null
              ? dom['active_mode'] == 'whitelist'
              : dom['is_whitelist'] == true;
          final tmpl = dom['template_domains'] == true;
          final ruZones = dom['exclude_ru_zones'] == true;
          final primaryList = isWhite
              ? (dom['whitelist'] as List? ??
                    dom['direct_domains'] as List? ??
                    const [])
              : (dom['blacklist'] as List? ??
                    dom['direct_domains'] as List? ??
                    const []);
          final cleaned = primaryList
              .map((e) => e.toString().trim().toLowerCase())
              .where((e) => e.isNotEmpty && e.contains('.'))
              .toSet()
              .take(1024)
              .join(',');
          s.zDomainWhitelist = isWhite;
          s.zTemplateDomains = tmpl;
          s.zExcludeRuZones = ruZones;
          s.zDirectDomains = cleaned;
          s.zDomainRouting = isWhite
              ? cleaned.isNotEmpty
              : (cleaned.isNotEmpty || tmpl || ruZones);
          changed = true;
        }
        if (_ips && decoded['ips'] is Map) {
          final ips = decoded['ips'] as Map;
          final isWhite = ips['active_mode'] != null
              ? ips['active_mode'] == 'whitelist'
              : ips['is_whitelist'] == true;
          final primaryList = isWhite
              ? (ips['whitelist'] as List? ??
                    ips['direct_ips'] as List? ??
                    const [])
              : (ips['blacklist'] as List? ??
                    ips['direct_ips'] as List? ??
                    const []);
          final cleaned = primaryList
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toSet()
              .take(1024)
              .join(',');
          s.zIpWhitelist = isWhite;
          s.zDirectIps = cleaned;
          s.zIpRouting = cleaned.isNotEmpty;
          changed = true;
        }
        return s;
      });
      await ConnectService().reloadAndroidRouting();
      if (!mounted) return;
      if (changed) {
        Navigator.of(context).pop();
        showMobileToast(context, S.mobRoutingImported);
      } else {
        showMobileToast(context, S.mobRoutingImportInvalid, isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return V2DialogContainer(
      title: S.mobRoutingTransferTitle,
      subtitle: S.mobRoutingImportExportSub,
      icon: Icons.swap_horiz_rounded,
      actions: Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: S.mobRoutingExportClipboard,
              icon: Icons.content_copy_rounded,
              style: V2PillStyle.outline,
              height: 48,
              fontSize: 13,
              onPressed: _exportRules,
            ),
          ),
          const SizedBox(width: V2Spacing.sm),
          Expanded(
            child: V2PillButton(
              text: S.mobRoutingImportClipboard,
              icon: Icons.content_paste_rounded,
              style: V2PillStyle.contrast,
              loading: _busy,
              height: 48,
              fontSize: 13,
              onPressed: _importRules,
            ),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _TransferCheckRow(
            title: S.mobRoutingTransferApps,
            checked: _apps,
            onChanged: (v) => setState(() => _apps = v),
            colors: c,
          ),
          const SizedBox(height: V2Spacing.xs),
          _TransferCheckRow(
            title: S.mobRoutingTransferDomains,
            checked: _domains,
            onChanged: (v) => setState(() => _domains = v),
            colors: c,
          ),
          const SizedBox(height: V2Spacing.xs),
          _TransferCheckRow(
            title: S.mobRoutingTransferIps,
            checked: _ips,
            onChanged: (v) => setState(() => _ips = v),
            colors: c,
          ),
        ],
      ),
    );
  }
}

class _TransferCheckRow extends StatelessWidget {
  const _TransferCheckRow({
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
                fontSize: 14,
                fontWeight: checked ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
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
