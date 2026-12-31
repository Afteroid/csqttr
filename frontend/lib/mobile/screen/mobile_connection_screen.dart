// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../l10n/app_locale.dart';
import '../../models/app_settings.dart';
import '../../models/profile_group.dart';
import '../../models/server_profile.dart';
import '../../service/android_vpn.dart';
import '../../service/connect.dart';
import '../../service/db.dart';
import '../../service/import.dart';
import '../../service/vk/token.dart';
import '../../service/wifi_auto_pause.dart';
import '../modals/mobile_add_profile_modals.dart';
import '../modals/mobile_profile_picker.dart';
import '../modals/v2_dialog_container.dart';
import '../widgets/v2_animations.dart';
import '../widgets/v2_buttons.dart';
import '../widgets/v2_card.dart';
import '../widgets/v2_flower_button.dart';
import '../widgets/v2_icons.dart';
import '../widgets/v2_tokens.dart';
import '../widgets/v2_top_bar.dart';

class MobileConnectionScreen extends StatefulWidget {
  const MobileConnectionScreen({
    super.key,
    required this.version,
    required this.onSettings,
    required this.onVersionClick,
  });

  final String version;
  final VoidCallback onSettings;
  final VoidCallback onVersionClick;

  @override
  State<MobileConnectionScreen> createState() => _MobileConnectionScreenState();
}

class _MobileConnectionScreenState extends State<MobileConnectionScreen> {
  static const double _profileCardHeight = 60;
  static const double _profileMenuBottomInset = _profileCardHeight + 14;

  bool _pickerOpen = false;
  bool _addMenuOpen = false;
  bool _hasWebTurnAccount = true;
  bool _hasVkToken = true;
  bool _authChecked = false;
  bool _authActionBusy = false;
  List<ServerProfile> _profiles = DbService.cachedProfiles ?? const [];
  AppSettings? _settings = DbService.cachedSettings;
  StreamSubscription<List<ServerProfile>>? _profilesSub;
  StreamSubscription<AppSettings?>? _settingsSub;

  @override
  void initState() {
    super.initState();
    ConnectService().addListener(_onConnectChanged);
    WifiAutoPauseService().addListener(_onWifiChanged);
    _loadInitial();
    _profilesSub = DbService.watchProfiles().listen((list) {
      if (mounted) setState(() => _profiles = list);
    });
    _settingsSub = DbService.watchSettings().listen((s) {
      if (mounted) {
        setState(() => _settings = s);
        unawaited(_refreshProviderAuth(s));
      }
    });
  }

  Future<void> _loadInitial() async {
    final results = await Future.wait<dynamic>([
      DbService.getProfiles(),
      DbService.getSettings(),
    ]);
    if (mounted) {
      final settings = results[1] as AppSettings;
      setState(() {
        _profiles = results[0] as List<ServerProfile>;
        _settings = settings;
      });
      await _refreshProviderAuth(settings);
    }
  }

  Future<void> _refreshProviderAuth(AppSettings? s) async {
    final provider = s?.zzProvider ?? 'vk_calls';
    if (Platform.isAndroid && (provider == 'dion' || provider == 'max')) {
      final has = await AndroidWebTurn.hasAccount(provider);
      if (mounted) {
        setState(() {
          _hasWebTurnAccount = has;
          _authChecked = true;
        });
      }
      return;
    }
    if (provider == 'vk_calls') {
      final needsVk =
          s?.hashes == 'Авто ВК' ||
          s?.hashes == 'Авто API' ||
          s?.workMode == 'Авто ВК';
      final has = needsVk ? await VkToken.has() : true;
      if (mounted) {
        setState(() {
          _hasVkToken = has;
          _authChecked = true;
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        _hasWebTurnAccount = true;
        _hasVkToken = true;
        _authChecked = true;
      });
    }
  }

  Future<void> _handleAuthAction(String provider) async {
    if (_authActionBusy) return;
    setState(() => _authActionBusy = true);
    try {
      if (provider == 'dion' || provider == 'max') {
        final ok = await AndroidWebTurn.login(provider);
        await _refreshProviderAuth(_settings);
        if (ok && mounted) {
          showMobileToast(context, S.mobWebTurnSignedIn);
        }
      } else {
        final err = await VkToken.login();
        await _refreshProviderAuth(_settings);
        if (!mounted) return;
        if (err != null) {
          showMobileToast(context, err, isError: true);
        } else {
          showMobileToast(context, S.mobVkSignedIn);
        }
      }
    } catch (e) {
      if (mounted) {
        showMobileToast(
          context,
          S.mobErrWebTurnPrepare(provider.toUpperCase(), e),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _authActionBusy = false);
    }
  }

  @override
  void dispose() {
    _profilesSub?.cancel();
    _settingsSub?.cancel();
    ConnectService().removeListener(_onConnectChanged);
    WifiAutoPauseService().removeListener(_onWifiChanged);
    super.dispose();
  }

  void _onConnectChanged() {
    if (mounted) setState(() {});
  }

  void _onWifiChanged() {
    if (mounted) setState(() {});
  }

  ServerProfile? get _activeProfile {
    if (_profiles.isEmpty) return null;
    final activeId = _settings?.activeProfileId;
    if (activeId != null) {
      for (final p in _profiles) {
        if (p.id == activeId) return p;
      }
    }
    return _profiles.first;
  }

  Future<void> _toggleTunnel() async {
    final state = ConnectService().state;
    if (state == ConnectState.disconnected && _activeProfile == null) {
      setState(() => _pickerOpen = true);
      return;
    }
    final error = await ConnectService().toggle();
    if (error != null && mounted) {
      showMobileToast(context, error, isError: true);
    }
  }

  Future<void> _importFromClipboard() async {
    final result = await ImportService.importFromClipboard();
    if (!mounted) return;
    if (result.hasError) {
      final msg = switch (result.problem!) {
        ImportProblem.emptyClipboard => S.mobNoClipboardLink,
        ImportProblem.readError => S.clipboardReadFailed,
        ImportProblem.invalidFormat => S.mobNoClipboardLink,
        ImportProblem.saveFailed => S.saveFailed,
      };
      showMobileToast(context, msg, isError: true);
      return;
    }
    showMobileToast(context, S.mobClipboardAdded);
  }

  String _headline(ConnectState state, bool pausedByWifi) {
    if (pausedByWifi) return S.mobWifiPausedBanner(null);
    switch (state) {
      case ConnectState.disconnected:
        return S.mobStatusDisconnected;
      case ConnectState.connecting:
        return S.mobStatusConnecting;
      case ConnectState.connected:
        return S.mobStatusConnected;
      case ConnectState.disconnecting:
        return S.mobStatusDisconnecting;
    }
  }

  String _providerLabel(String provider) => switch (provider) {
    'vk_workspace' => S.mobProviderVkWorkspace,
    'dion' => S.mobProviderDion,
    'max' => S.mobProviderMax,
    _ => S.mobProviderVkCalls,
  };

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final connectState = ConnectService().state;
    final pausedByWifi = WifiAutoPauseService().pausedByWifi;
    final busy = connectState != ConnectState.disconnected;
    final active = _activeProfile;
    final displayTitle = active != null
        ? profileDisplayTitle(active)
        : S.mobNoProfile;
    final notice = ConnectService().lastServerNotice;
    final provider = _settings?.zzProvider ?? 'vk_calls';
    final needsWebTurnLogin =
        _authChecked &&
        Platform.isAndroid &&
        (provider == 'dion' || provider == 'max') &&
        !_hasWebTurnAccount &&
        !busy;
    final needsVkLogin =
        _authChecked &&
        provider == 'vk_calls' &&
        !_hasVkToken &&
        !busy &&
        (_settings?.hashes == 'Авто ВК' ||
            _settings?.hashes == 'Авто API' ||
            _settings?.workMode == 'Авто ВК');

    return PopScope(
      canPop: !_pickerOpen && !_addMenuOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          setState(() {
            _pickerOpen = false;
            _addMenuOpen = false;
          });
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: V2Sizes.screenPadding),
        child: Stack(
          children: [
            Column(
              children: [
                V2TopBar(
                  version: widget.version,
                  onSettings: widget.onSettings,
                  onVersionClick: widget.onVersionClick,
                  actions: [
                    V2CircleIconButton(
                      svgIcon: V2Icons.plus,
                      onPressed: () =>
                          setState(() => _addMenuOpen = !_addMenuOpen),
                    ),
                  ],
                ),
                if (notice != null && notice.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: V2Card(
                      color: c.bottomSurface,
                      borderRadius: V2Radii.row,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.campaign_outlined,
                            size: 18,
                            color: c.warning,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              notice,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (needsWebTurnLogin || needsVkLogin)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: V2Card(
                      onTap: _authActionBusy
                          ? null
                          : () => _handleAuthAction(provider),
                      color: c.bottomSurface,
                      borderColor: c.outline.withValues(alpha: 0.8),
                      borderRadius: V2Radii.row,
                      padding: const EdgeInsets.fromLTRB(12, 9, 9, 9),
                      child: Row(
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: c.field,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.person_outline_rounded,
                              size: 16,
                              color: c.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              needsWebTurnLogin
                                  ? S.mobWebTurnAuthNeeded(
                                      _providerLabel(provider),
                                    )
                                  : S.mobVkAuthNeededBanner,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            height: 32,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: c.contrast,
                              borderRadius: BorderRadius.circular(V2Radii.pill),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              _authActionBusy ? '...' : S.mobWebTurnSignIn,
                              style: TextStyle(
                                color: c.onContrast,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Expanded(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        V2FlowerButton(
                          state: connectState,
                          onTap: _toggleTunnel,
                        ),
                        const SizedBox(height: V2Spacing.xxl),
                        Text(
                          _headline(connectState, pausedByWifi),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: V2Fonts.display,
                            color: c.textPrimary,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: V2Spacing.xs),
                        _ConnectionHintText(
                          connectState: connectState,
                          pausedByWifi: pausedByWifi,
                          hasActiveProfile: active != null,
                          providerPrefix: provider != 'vk_calls'
                              ? '${_providerLabel(provider)} · '
                              : '',
                          color: c.textMuted,
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: V2Spacing.sm),
                  child: V2Card(
                    onTap: () => setState(() => _pickerOpen = !_pickerOpen),
                    color: c.bottomSurface,
                    borderRadius: V2Radii.hero,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 6,
                    ),
                    child: SizedBox(
                      height: 48,
                      child: Row(
                        children: [
                          V2SvgIcon(
                            svg: V2Icons.flame,
                            size: 22,
                            color: c.textPrimary,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: V2Fonts.display,
                                color: c.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                          Icon(
                            _pickerOpen
                                ? Icons.keyboard_arrow_down_rounded
                                : Icons.keyboard_arrow_up_rounded,
                            size: 22,
                            color: c.textPrimary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (_pickerOpen)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _pickerOpen = false),
                  child: const SizedBox.expand(),
                ),
              ),
            Positioned.fill(
              child: V2Animations.overlaySwitcher(
                skipKey: const ValueKey('profile_picker_closed'),
                child: !_pickerOpen
                    ? const SizedBox.shrink(
                        key: ValueKey('profile_picker_closed'),
                      )
                    : LayoutBuilder(
                        key: const ValueKey('profile_picker_open'),
                        builder: (context, constraints) {
                          final maxHeight =
                              (constraints.maxHeight -
                                      V2Sizes.topBarHeight -
                                      _profileMenuBottomInset -
                                      V2Spacing.sm)
                                  .clamp(120.0, 420.0);
                          return Align(
                            alignment: Alignment.bottomCenter,
                            child: Padding(
                              padding: const EdgeInsets.only(
                                bottom: _profileMenuBottomInset,
                              ),
                              child: MobileProfilePickerMenu(
                                profiles: _profiles,
                                activeProfileId: active?.id,
                                tunnelBusy: busy,
                                maxHeight: maxHeight,
                                onDismiss: () =>
                                    setState(() => _pickerOpen = false),
                                onEditProfile: (p) =>
                                    showMobileEditProfileModal(
                                      context,
                                      profile: p,
                                    ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
            Positioned.fill(
              child: V2AddProfileMenuOverlay(
                visible: _addMenuOpen,
                onDismiss: () => setState(() => _addMenuOpen = false),
                onManual: () => showMobileEditProfileModal(context),
                onFromClipboard: _importFromClipboard,
                onFromSubscription: () =>
                    showMobileSubscriptionImportModal(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConnectionHintText extends StatefulWidget {
  const _ConnectionHintText({
    required this.connectState,
    required this.pausedByWifi,
    required this.hasActiveProfile,
    required this.providerPrefix,
    required this.color,
  });

  final ConnectState connectState;
  final bool pausedByWifi;
  final bool hasActiveProfile;
  final String providerPrefix;
  final Color color;

  @override
  State<_ConnectionHintText> createState() => _ConnectionHintTextState();
}

class _ConnectionHintTextState extends State<_ConnectionHintText> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _ConnectionHintText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connectState != widget.connectState ||
        oldWidget.pausedByWifi != widget.pausedByWifi) {
      _syncTimer();
    }
  }

  void _syncTimer() {
    final active =
        widget.connectState == ConnectState.connected && !widget.pausedByWifi;
    if (active && _timer == null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!active && _timer != null) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static String _formatDuration(Duration d) {
    final total = d.inSeconds.clamp(0, 86400 * 30);
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  String _text() {
    if (widget.pausedByWifi) {
      return S.mobWifiPausedBanner(WifiAutoPauseService().currentSsid);
    }
    final prefix = widget.providerPrefix;
    switch (widget.connectState) {
      case ConnectState.disconnecting:
        return S.mobHintDisconnecting;
      case ConnectState.connecting:
        return '$prefix${S.mobHintConnecting}';
      case ConnectState.connected:
        final since = ConnectService().connectedAt;
        if (since == null) return '$prefix${S.mobHintActive('00:00')}';
        final diff = DateTime.now().difference(since);
        return '$prefix${S.mobHintActive(_formatDuration(diff))}';
      case ConnectState.disconnected:
        final base = widget.hasActiveProfile
            ? S.mobHintTapToConnect
            : S.mobHintCheckProfile;
        return '$prefix$base';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      _text(),
      textAlign: TextAlign.center,
      style: TextStyle(color: widget.color, fontSize: 13),
    );
  }
}
