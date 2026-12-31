// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../service/browser.dart';
import '../../service/db.dart';
import '../../service/update.dart';
import '../modals/mobile_settings_dialogs.dart';
import '../modals/mobile_update_modal.dart';
import '../widgets/v2_animations.dart';
import '../widgets/v2_bottom_bar.dart';
import '../widgets/v2_tokens.dart';
import 'mobile_about_screen.dart';
import 'mobile_connection_screen.dart';
import 'mobile_deploy_screen.dart';
import 'mobile_guide_screen.dart';
import 'mobile_logs_screen.dart';
import 'mobile_routing_screen.dart';
import 'mobile_server_detail_screen.dart';
import 'mobile_settings_screen.dart';

enum _MobileOverlay { none, settings, guide, about, serverDetail }

class MobileRoot extends StatefulWidget {
  const MobileRoot({super.key, this.checkUpdates = true});

  final bool checkUpdates;

  @override
  State<MobileRoot> createState() => _MobileRootState();
}

class _MobileRootState extends State<MobileRoot> {
  MobileTab _tab = MobileTab.connection;
  final Set<MobileTab> _visitedTabs = {MobileTab.connection};
  _MobileOverlay _overlay = _MobileOverlay.none;
  _MobileOverlay _settingsReturnOverlay = _MobileOverlay.none;
  String? _selectedServerId;
  String _version = 'V 3.0.0';

  @override
  void initState() {
    super.initState();
    unawaited(_loadVersion());
    if (widget.checkUpdates) {
      unawaited(_checkForUpdates());
    }
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted && info.version.isNotEmpty) {
        setState(() => _version = 'V ${info.version}');
      }
    } catch (_) {}
  }

  Future<void> _checkForUpdates() async {
    await Future<void>.delayed(const Duration(seconds: 2));
    final result = await UpdateService.autoCheck();
    if (!mounted || result is! UpdateAvailable) return;
    if (UpdateService.isUpdateDismissed || UpdateService.updateModalShown) {
      return;
    }
    UpdateService.updateModalShown = true;
    final openReleases = await UpdateModal.show(context, result);
    if (!mounted) return;
    if (!openReleases) {
      await DbService.updateSettings(
        (s) => s..skipUpdateVersion = result.version,
      );
    } else {
      await UrlService.openInBrowser(UpdateService.releasesPage);
    }
  }

  void _handleBack() {
    setState(() {
      if (_overlay == _MobileOverlay.about ||
          _overlay == _MobileOverlay.guide) {
        _overlay = _MobileOverlay.settings;
      } else if (_overlay == _MobileOverlay.settings) {
        _overlay = _settingsReturnOverlay;
      } else {
        _overlay = _MobileOverlay.none;
      }
    });
  }

  void _openSettingsFrom(_MobileOverlay returnTo) {
    setState(() {
      _settingsReturnOverlay = returnTo;
      _overlay = _MobileOverlay.settings;
    });
  }

  void _selectTab(MobileTab tab) {
    setState(() {
      _tab = tab;
      _visitedTabs.add(tab);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: V2ThemeService.instance,
      builder: (context, _) {
        final isDark = V2ThemeService.instance.isDarkFor(context);
        final colors = isDark ? V2ColorScheme.dark : V2ColorScheme.light;

        return V2ThemeScope(
          colors: colors,
          isDark: isDark,
          child: PopScope(
            canPop: _overlay == _MobileOverlay.none,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && _overlay != _MobileOverlay.none) {
                _handleBack();
              }
            },
            child: Scaffold(
              backgroundColor: colors.background,
              body: SafeArea(
                child: Stack(
                  children: [
                    TickerMode(
                      enabled: _overlay == _MobileOverlay.none,
                      child: IgnorePointer(
                        ignoring: _overlay != _MobileOverlay.none,
                        child: _buildMainShell(),
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        ignoring: _overlay == _MobileOverlay.none,
                        child: V2Animations.overlaySwitcher(
                          skipKey: const ValueKey('overlay_empty'),
                          child: _buildOverlay(colors),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMainShell() {
    final isMainActive = _overlay == _MobileOverlay.none;
    return Column(
      key: const ValueKey('overlay_none'),
      children: [
        Expanded(
          child: V2TabSwitcher(
            index: _tab.index,
            children: [
              TickerMode(
                enabled: isMainActive && _tab == MobileTab.connection,
                child: RepaintBoundary(
                  child: MobileConnectionScreen(
                    version: _version,
                    onSettings: () => _openSettingsFrom(_MobileOverlay.none),
                    onVersionClick: () =>
                        showMobileVersionSheet(context, _version),
                  ),
                ),
              ),
              TickerMode(
                enabled: isMainActive && _tab == MobileTab.logs,
                child: RepaintBoundary(
                  child: _visitedTabs.contains(MobileTab.logs)
                      ? MobileLogsScreen(
                          version: _version,
                          onSettings: () =>
                              _openSettingsFrom(_MobileOverlay.none),
                          onVersionClick: () =>
                              showMobileVersionSheet(context, _version),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
              TickerMode(
                enabled: isMainActive && _tab == MobileTab.deploy,
                child: RepaintBoundary(
                  child: _visitedTabs.contains(MobileTab.deploy)
                      ? MobileDeployScreen(
                          version: _version,
                          onSettings: () =>
                              _openSettingsFrom(_MobileOverlay.none),
                          onVersionClick: () =>
                              showMobileVersionSheet(context, _version),
                          onOpenServer: (id) => setState(() {
                            _selectedServerId = id;
                            _overlay = _MobileOverlay.serverDetail;
                          }),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
              TickerMode(
                enabled: isMainActive && _tab == MobileTab.routing,
                child: RepaintBoundary(
                  child: _visitedTabs.contains(MobileTab.routing)
                      ? MobileRoutingScreen(
                          version: _version,
                          onSettings: () =>
                              _openSettingsFrom(_MobileOverlay.none),
                          onVersionClick: () =>
                              showMobileVersionSheet(context, _version),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            V2Sizes.screenPadding,
            0,
            V2Sizes.screenPadding,
            V2Sizes.bottomBarMargin,
          ),
          child: V2BottomBar(selected: _tab, onSelect: _selectTab),
        ),
      ],
    );
  }

  Widget _buildOverlay(V2ColorScheme colors) {
    switch (_overlay) {
      case _MobileOverlay.settings:
        return ColoredBox(
          key: const ValueKey('overlay_settings'),
          color: colors.background,
          child: MobileSettingsScreen(
            version: _version,
            onBack: () => setState(() => _overlay = _settingsReturnOverlay),
            onGuide: () => setState(() => _overlay = _MobileOverlay.guide),
            onAbout: () => setState(() => _overlay = _MobileOverlay.about),
          ),
        );
      case _MobileOverlay.guide:
        return ColoredBox(
          key: const ValueKey('overlay_guide'),
          color: colors.background,
          child: MobileGuideScreen(
            onBack: () => setState(() => _overlay = _MobileOverlay.settings),
          ),
        );
      case _MobileOverlay.about:
        return ColoredBox(
          key: const ValueKey('overlay_about'),
          color: colors.background,
          child: MobileAboutScreen(
            version: _version,
            onBack: () => setState(() => _overlay = _MobileOverlay.settings),
          ),
        );
      case _MobileOverlay.serverDetail:
        return ColoredBox(
          key: ValueKey('overlay_server_${_selectedServerId ?? ''}'),
          color: colors.background,
          child: MobileServerDetailScreen(
            serverId: _selectedServerId ?? '',
            appVersion: _version,
            onBack: () => setState(() => _overlay = _MobileOverlay.none),
            onSettings: () => _openSettingsFrom(_MobileOverlay.serverDetail),
            onGoToConnection: () => setState(() {
              _overlay = _MobileOverlay.none;
              _tab = MobileTab.connection;
              _visitedTabs.add(MobileTab.connection);
            }),
          ),
        );
      case _MobileOverlay.none:
        return const SizedBox.shrink(key: ValueKey('overlay_empty'));
    }
  }
}
