// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../l10n/app_locale.dart';
import '../../models/app_settings.dart';
import '../../service/android_vpn.dart';
import '../../service/browser.dart';
import '../../service/connect.dart';
import '../../service/db.dart';
import '../../service/logs.dart';
import '../../service/turn_subnets.dart';
import '../../service/update.dart';
import '../../service/vk/token.dart';
import '../../service/wifi_auto_pause.dart';
import '../modals/mobile_settings_dialogs.dart';
import '../modals/v2_dialog_container.dart';
import '../widgets/v2_buttons.dart';
import '../widgets/v2_card.dart';
import '../widgets/v2_hero_card.dart';
import '../widgets/v2_icons.dart';
import '../widgets/v2_setting_row.dart';
import '../widgets/v2_tokens.dart';
import '../widgets/v2_top_bar.dart';
import '../widgets/v2_top_blur.dart';

class MobileSettingsScreen extends StatefulWidget {
  const MobileSettingsScreen({
    super.key,
    required this.version,
    required this.onBack,
    required this.onAbout,
    this.onGuide,
  });

  final String version;
  final VoidCallback onBack;
  final VoidCallback onAbout;
  final VoidCallback? onGuide;

  @override
  State<MobileSettingsScreen> createState() => _MobileSettingsScreenState();
}

class _MobileSettingsScreenState extends State<MobileSettingsScreen> {
  static const List<String> _workModes = ['Звонки', 'Авто ВК', 'Капча'];
  static const List<String> _hashModes = ['Авто ВК', 'Авто API', 'Ручной'];
  static const List<String> _maskingModes = ['Простая', 'Средняя'];
  static const List<String> _fingerprints = [
    'Firefox',
    'Chrome',
    'Edge',
    'Opera',
  ];
  static const List<String> _transports = ['udp', 'tcp_tls'];
  static const List<String> _goobyStrategies = [
    'current',
    'gentle',
    'extended',
  ];
  static const List<String> _dnsOptions = [
    'default',
    'cloudflare',
    'google',
    'quad9',
    'custom',
  ];

  AppSettings? _settings = DbService.cachedSettings;
  bool _hasToken = false;
  String? _vkDisplayName;
  String? _vkAvatarUrl;
  bool _hasWebTurnAccount = false;
  String? _webTurnGroupId;
  String? _webTurnDisplayName;
  String? _webTurnAvatarUrl;
  bool _dionConfActive = false;
  bool _vkLoginBusy = false;
  bool _webTurnLoginBusy = false;
  StreamSubscription<AppSettings?>? _sub;

  @override
  void initState() {
    super.initState();
    _loadInitial();
    _sub = DbService.watchSettings().listen((s) {
      if (mounted) {
        setState(() => _settings = s);
        _refreshWebTurnAccount();
      }
    });
    _refreshToken();
    _refreshWebTurnAccount();
  }

  Future<void> _loadInitial() async {
    final settings = await DbService.getSettings();
    if (mounted) {
      setState(() => _settings = settings);
      await _refreshWebTurnAccount();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _refreshToken() async {
    final has = await VkToken.has();
    String? displayName;
    String? avatarUrl;
    if (has) {
      final info = await VkToken.fetchProfileInfo();
      displayName = info.displayName;
      avatarUrl = info.avatarUrl;
    }
    if (mounted) {
      setState(() {
        _hasToken = has;
        _vkDisplayName = displayName;
        _vkAvatarUrl = avatarUrl;
      });
    }
  }

  Future<void> _refreshWebTurnAccount() async {
    if (!Platform.isAndroid) return;
    final provider = _settings?.zzProvider ?? 'vk_calls';
    if (provider != 'dion' && provider != 'max') {
      if (mounted &&
          (_hasWebTurnAccount ||
              _webTurnGroupId != null ||
              _webTurnDisplayName != null ||
              _webTurnAvatarUrl != null ||
              _dionConfActive)) {
        setState(() {
          _hasWebTurnAccount = false;
          _webTurnGroupId = null;
          _webTurnDisplayName = null;
          _webTurnAvatarUrl = null;
          _dionConfActive = false;
        });
      }
      return;
    }
    final info = await AndroidWebTurn.getAccountInfo(provider);
    final confActive = provider == 'dion'
        ? await AndroidWebTurn.isDionConferenceActive()
        : false;
    if (mounted) {
      setState(() {
        _hasWebTurnAccount = info.signedIn;
        _webTurnGroupId = info.groupId;
        _webTurnDisplayName = info.displayName;
        _webTurnAvatarUrl = info.avatarUrl;
        _dionConfActive = confActive;
      });
    }
  }

  Future<void> _loginVk() async {
    if (_vkLoginBusy) return;
    setState(() => _vkLoginBusy = true);
    try {
      final err = await VkToken.login();
      await _refreshToken();
      if (!mounted) return;
      if (err != null) {
        showMobileToast(context, err, isError: true);
      } else {
        showMobileToast(context, S.mobVkSignedIn);
      }
    } finally {
      if (mounted) setState(() => _vkLoginBusy = false);
    }
  }

  Future<void> _loginWebTurn(String provider) async {
    if (_webTurnLoginBusy) return;
    setState(() => _webTurnLoginBusy = true);
    try {
      final ok = await AndroidWebTurn.login(provider);
      await _refreshWebTurnAccount();
      if (!mounted) return;
      if (ok) {
        showMobileToast(context, S.mobWebTurnSignedIn);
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
      if (mounted) setState(() => _webTurnLoginBusy = false);
    }
  }

  static String _providerLabel(String v) => switch (v) {
    'vk_workspace' => S.mobProviderVkWorkspace,
    'dion' => S.mobProviderDion,
    'max' => S.mobProviderMax,
    _ => S.mobProviderVkCalls,
  };

  static String _workModeLabel(String v) => switch (v) {
    'Капча' => S.optCaptcha,
    'Звонки' => S.optCalls,
    'Авто ВК' => S.optAutoVk,
    _ => v,
  };

  static String _hashModeLabel(String v) => switch (v) {
    'Ручной' => S.optManual,
    'Авто API' => S.optAutoApi,
    'Авто ВК' => S.optAutoVk,
    _ => v,
  };

  static String _maskingLabel(String v) => switch (v) {
    'Средняя' => S.optMaskMedium,
    _ => S.optMaskSimple,
  };

  static String _transportLabel(String v) => switch (v) {
    'tcp_tls' => S.mobTurnTransportTcpTls,
    _ => S.mobTurnTransportUdp,
  };

  static String _goobyStrategyLabel(String v) => switch (v) {
    'gentle' => S.mobGoobyStrategyGentle,
    'extended' => S.mobGoobyStrategyExtended,
    _ => S.mobGoobyStrategyCurrent,
  };

  static String _dnsLabel(String v) => switch (v) {
    'cloudflare' => S.mobVpnDnsCloudflare,
    'google' => S.mobVpnDnsGoogle,
    'quad9' => S.mobVpnDnsQuad9,
    'custom' => S.mobVpnDnsCustom,
    _ => S.mobVpnDnsDefault,
  };

  static String _themeLabel(String v) => switch (v) {
    'system' => S.mobThemeSystem,
    'light' => S.mobThemeLight,
    _ => S.mobThemeDark,
  };

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final s = _settings;
    final tunnelBusy = ConnectService().state != ConnectState.disconnected;

    final provider = s?.zzProvider ?? 'vk_calls';
    final workMode = s?.workMode ?? 'Звонки';
    final hashMode = s?.hashes ?? 'Авто ВК';
    final masking = s?.masking ?? 'Простая';
    final rawFingerprint = s?.fingerprint ?? 'Firefox';
    final fingerprint = _fingerprints.contains(rawFingerprint)
        ? rawFingerprint
        : 'Firefox';
    final extraThreads = s?.extraThreads ?? false;
    final turnTransport = s?.zzTurnTransport ?? 'udp';
    final goobyEnabled = s?.zzGoobyEnabled ?? false;
    final goobyStrategy = s?.zzGoobyStrategy ?? 'current';
    final subnetId = s?.zzTurnSubnetId ?? '';
    final activeSubnet = TurnSubnetRegistry.getSubnet(subnetId);
    final rawDns = s?.zzVpnDns ?? 'default';
    final isCustomDns = rawDns.startsWith('custom:');
    final dnsMode = isCustomDns
        ? 'custom'
        : (_dnsOptions.contains(rawDns) ? rawDns : 'default');
    final customDnsIps = parseCustomVpnDnsIps(rawDns);
    final wifiAutoPause = s?.zzWifiAutoPause ?? false;
    final wifiSsids = decodeWifiSsids(s?.zzWifiSelectedSsids);
    final batterySaver = s?.zzBatterySaver ?? false;
    final diagnosticsEnabled = s?.zzDiagnosticsEnabled ?? false;
    final manualHashesCount = (s?.customHashes ?? '')
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .length;
    final isManualHash = hashMode == 'Ручной' && workMode != 'Авто ВК';
    final providers = Platform.isAndroid
        ? const ['vk_calls', 'vk_workspace', 'dion', 'max']
        : const ['vk_calls', 'vk_workspace'];

    return V2ScrollHeaderScaffold(
      topBar: V2TopBar(onBack: widget.onBack, title: S.mobSettingsTitle),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          V2Sizes.screenPadding,
          V2Sizes.topBarHeight + 8,
          V2Sizes.screenPadding,
          V2Spacing.xxl,
        ),
        children: [
          V2HeroCard(
            title: S.mobAppName,
            version: widget.version,
            showGithub: true,
            onBadgeClick: () => showMobileVersionSheet(context, widget.version),
            onGithubClick: () =>
                UrlService.openInBrowser(UpdateService.releasesPage),
          ),
          const SizedBox(height: V2Spacing.sm),
          V2SettingsSection(S.mobSectionAuthMethods),
          const SizedBox(height: V2Spacing.sm),

          // Карточка статуса входа и профиля (1-to-1 со скрином)
          _buildConnectionAccountCard(
            c: c,
            provider: provider,
            workMode: workMode,
            isManualHash: isManualHash,
            tunnelBusy: tunnelBusy,
          ),
          const SizedBox(height: V2Spacing.sm),

          // Провайдер TURN
          V2DropdownSetting(
            title: S.mobProviderTitle,
            value: providers.contains(provider) ? provider : 'vk_calls',
            options: providers,
            optionLabel: _providerLabel,
            enabled: !tunnelBusy,
            onTitleInfo: () => showMobileTextInfoDialog(
              context,
              title: S.mobProviderTitle,
              body: S.mobProviderInfoBody,
            ),
            onSelected: (v) async {
              await DbService.updateSettings((st) => st..zzProvider = v);
              await _refreshWebTurnAccount();
            },
          ),

          if (provider == 'dion' || provider == 'max') ...[
            if (provider == 'max' && _hasWebTurnAccount) ...[
              const SizedBox(height: V2Spacing.sm),
              V2ActionSetting(
                title: S.mobMaxChatRowTitle,
                subtitle:
                    (_webTurnGroupId != null && _webTurnGroupId!.isNotEmpty)
                    ? _webTurnGroupId
                    : null,
                action: _webTurnLoginBusy ? '...' : S.mobWebTurnRelogin,
                enabled: !_webTurnLoginBusy && !tunnelBusy,
                onTap: () => _loginWebTurn('max'),
              ),
            ],
            if (provider == 'dion' && _hasWebTurnAccount) ...[
              const SizedBox(height: V2Spacing.sm),
              V2ActionSetting(
                title: S.mobDionAccountRowTitle,
                action: _webTurnLoginBusy ? '...' : S.mobWebTurnRelogin,
                enabled: !_webTurnLoginBusy && !tunnelBusy,
                onTap: () => _loginWebTurn('dion'),
              ),
            ],
            if (provider == 'dion' && _dionConfActive) ...[
              const SizedBox(height: V2Spacing.sm),
              V2ActionSetting(
                title: S.mobDionCloseConf,
                action: S.mobOpenAction,
                onTap: () async {
                  await AndroidWebTurn.closeDionConference();
                  await _refreshWebTurnAccount();
                  if (context.mounted) {
                    showMobileToast(context, S.mobDionCloseConf);
                  }
                },
              ),
            ],
          ],

          if (provider == 'vk_calls') ...[
            const SizedBox(height: V2Spacing.sm),
            if (isManualHash)
              // Объединённая карточка (Режим хешей + Ручные VK хеши) 1-to-1 с V2SettingsScreen.kt
              V2Card(
                color: c.bottomSurface,
                borderRadius: V2Radii.row,
                padding: EdgeInsets.zero,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 52),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                S.mobHashModeTitle,
                                style: TextStyle(
                                  color: tunnelBusy
                                      ? c.textMuted
                                      : c.textPrimary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            V2InfoHelpButton(
                              onTap: () => showMobileTextInfoDialog(
                                context,
                                title: S.mobHashModeTitle,
                                body: S.mobHashModeInfoBody,
                              ),
                            ),
                            const SizedBox(width: 8),
                            V2DropdownPill(
                              value: hashMode,
                              options: _hashModes,
                              optionLabel: _hashModeLabel,
                              enabled: !tunnelBusy,
                              onSelected: (v) async {
                                await DbService.updateSettings(
                                  (st) => st..hashes = v,
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Divider(height: 1, thickness: 1, color: c.field),
                    ),
                    InkWell(
                      onTap: tunnelBusy
                          ? null
                          : () => showMobileHashesDialog(
                              context,
                              s?.customHashes ?? '',
                            ),
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(V2Radii.row),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 6,
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 52),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  S.mobManualHashes,
                                  style: TextStyle(
                                    color: tunnelBusy
                                        ? c.textMuted
                                        : c.textPrimary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                S.mobManualHashesCount(manualHashesCount),
                                style: TextStyle(
                                  color: c.textSecondary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const V2Chevron(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              V2DropdownSetting(
                title: S.mobHashModeTitle,
                value: hashMode,
                options: _hashModes,
                optionLabel: _hashModeLabel,
                enabled: !tunnelBusy,
                onTitleInfo: () => showMobileTextInfoDialog(
                  context,
                  title: S.mobHashModeTitle,
                  body: S.mobHashModeInfoBody,
                ),
                onSelected: (v) async {
                  await DbService.updateSettings((st) => st..hashes = v);
                },
              ),
              const SizedBox(height: V2Spacing.sm),
              V2ActionSetting(
                title: S.mobVkAccountsTitle,
                action: S.mobOpenAction,
                enabled: !tunnelBusy,
                onTap: () async {
                  await showMobileVkAccountsDialog(context);
                  await _refreshToken();
                },
              ),
            ],
            const SizedBox(height: V2Spacing.sm),
            V2DropdownSetting(
              title: S.workMode,
              value: workMode,
              options: _workModes,
              optionLabel: _workModeLabel,
              enabled: !tunnelBusy,
              onTitleInfo: () => showMobileTextInfoDialog(
                context,
                title: S.workMode,
                body: S.mobWorkModeInfoBody,
              ),
              onSelected: (v) async {
                await DbService.updateSettings((st) => st..workMode = v);
              },
            ),
          ],

          const SizedBox(height: V2Spacing.md),
          V2SettingsSection(S.mobSectionConnection),
          if (provider == 'vk_calls' && workMode != 'Авто ВК') ...[
            const SizedBox(height: V2Spacing.sm),
            V2SwitchSetting(
              title: S.extraThreads,
              checked: extraThreads,
              enabled: !tunnelBusy,
              onInfoClick: () => showMobileTextInfoDialog(
                context,
                title: S.extraThreads,
                body: S.mobExtraThreadsInfoBody,
              ),
              onChanged: (v) async {
                await DbService.updateSettings((st) => st..extraThreads = v);
              },
            ),
          ],

          const SizedBox(height: V2Spacing.sm),
          V2DropdownSetting(
            title: S.masking,
            value: masking,
            options: _maskingModes,
            optionLabel: _maskingLabel,
            enabled: !tunnelBusy,
            onSelected: (v) async {
              await DbService.updateSettings((st) => st..masking = v);
            },
          ),

          const SizedBox(height: V2Spacing.sm),
          V2DropdownSetting(
            title: S.mobTurnTransport,
            value: turnTransport,
            options: _transports,
            optionLabel: _transportLabel,
            enabled: !tunnelBusy,
            onTitleInfo: () => showMobileTextInfoDialog(
              context,
              title: S.mobTurnTransport,
              body: S.mobTurnTransportInfoBody,
            ),
            onSelected: (v) async {
              await DbService.updateSettings((st) => st..zzTurnTransport = v);
            },
          ),

          if (turnTransport == 'tcp_tls') ...[
            const SizedBox(height: V2Spacing.sm),
            V2SwitchSetting(
              title: S.mobGoobyTitle,
              subtitle: S.mobGoobySubtitle,
              checked: goobyEnabled,
              enabled: !tunnelBusy,
              onChanged: (v) async {
                await DbService.updateSettings((st) => st..zzGoobyEnabled = v);
              },
            ),
            if (goobyEnabled) ...[
              const SizedBox(height: V2Spacing.sm),
              V2DropdownSetting(
                title: S.mobGoobyStrategy,
                value: goobyStrategy,
                options: _goobyStrategies,
                optionLabel: _goobyStrategyLabel,
                enabled: !tunnelBusy,
                onSelected: (v) async {
                  await DbService.updateSettings(
                    (st) => st..zzGoobyStrategy = v,
                  );
                },
              ),
            ],
          ],

          if (provider != 'dion') ...[
            const SizedBox(height: V2Spacing.sm),
            V2ActionSetting(
              title: S.mobTurnSubnetsTitle,
              action: activeSubnet?.title ?? S.mobConfigureAction,
              onTap: () {
                if (s != null) showMobileTurnSubnetsDialog(context, s);
              },
            ),
          ],

          const SizedBox(height: V2Spacing.sm),
          V2DropdownSetting(
            title: S.fingerprint,
            value: fingerprint,
            options: _fingerprints,
            enabled: !tunnelBusy,
            onSelected: (v) async {
              await DbService.updateSettings((st) => st..fingerprint = v);
            },
          ),

          const SizedBox(height: V2Spacing.sm),
          V2DropdownSetting(
            title: S.mobVpnDnsTitle,
            value: dnsMode,
            options: _dnsOptions,
            optionLabel: _dnsLabel,
            enabled: !tunnelBusy,
            onSelected: (v) async {
              if (v == 'custom') {
                final entered = await showMobileCustomDnsDialog(
                  context,
                  initialDns: customDnsIps,
                );
                if (entered == null) return;
                await DbService.updateSettings(
                  (st) => st..zzVpnDns = 'custom:$entered',
                );
                return;
              }
              await DbService.updateSettings((st) => st..zzVpnDns = v);
            },
          ),
          if (isCustomDns) ...[
            const SizedBox(height: V2Spacing.sm),
            V2ActionSetting(
              title: S.mobVpnDnsAddressTitle,
              action: customDnsIps.isNotEmpty
                  ? customDnsIps
                  : S.mobVpnDnsAddressEmpty,
              enabled: !tunnelBusy,
              onTap: () async {
                final entered = await showMobileCustomDnsDialog(
                  context,
                  initialDns: customDnsIps,
                );
                if (entered == null) return;
                await DbService.updateSettings(
                  (st) => st..zzVpnDns = 'custom:$entered',
                );
              },
            ),
          ],

          if (Platform.isAndroid) ...[
            const SizedBox(height: V2Spacing.sm),
            V2SwitchSetting(
              title: S.mobWifiAutoPauseTitle,
              checked: wifiAutoPause,
              onInfoClick: () => showMobileTextInfoDialog(
                context,
                title: S.mobWifiAutoPauseTitle,
                body: S.mobWifiAutoPauseInfoBody,
              ),
              onChanged: (v) async {
                await DbService.updateSettings((st) => st..zzWifiAutoPause = v);
              },
            ),
            if (wifiAutoPause) ...[
              const SizedBox(height: V2Spacing.sm),
              V2ActionSetting(
                title: S.mobWifiNetworksPauseTitle,
                action: wifiSsids.isEmpty
                    ? S.mobWifiAllLabel
                    : '${wifiSsids.length}',
                onTap: () {
                  if (s != null) showMobileWifiNetworksDialog(context, s);
                },
              ),
            ],
            const SizedBox(height: V2Spacing.sm),
            V2SwitchSetting(
              title: S.mobBatterySaverTitle,
              subtitle: S.mobBatterySaverSubtitle,
              checked: batterySaver,
              onChanged: (v) async {
                await DbService.updateSettings((st) => st..zzBatterySaver = v);
                await AndroidVpn.setBatterySaver(v);
              },
            ),
          ],

          const SizedBox(height: V2Spacing.md),
          V2SettingsSection(S.mobSectionApp),
          const SizedBox(height: V2Spacing.sm),

          V2SwitchSetting(
            title: S.mobDiagnosticsTitle,
            checked: diagnosticsEnabled,
            enabled: !tunnelBusy,
            onChanged: (v) async {
              LogService.setDeveloperMode(v);
              await DbService.updateSettings(
                (st) => st..zzDiagnosticsEnabled = v,
              );
            },
          ),
          const SizedBox(height: V2Spacing.sm),
          V2ActionSetting(
            title: S.mobResourcesTitle,
            action: S.mobOpenAction,
            onTap: () => showMobileResourcesDialog(context),
          ),
          const SizedBox(height: V2Spacing.sm),
          V2DropdownSetting(
            title: S.mobThemeTitle,
            value: V2ThemeService.instance.mode.name,
            options: const ['system', 'dark', 'light'],
            optionLabel: _themeLabel,
            onSelected: (v) async {
              final next = V2ThemeModeSetting.values.firstWhere(
                (e) => e.name == v,
                orElse: () => V2ThemeModeSetting.dark,
              );
              await V2ThemeService.instance.setMode(next);
            },
          ),
          const SizedBox(height: V2Spacing.sm),
          V2DropdownSetting(
            title: S.mobLanguage,
            value: LocaleService.isEnglish ? 'en' : 'ru',
            options: const ['ru', 'en'],
            optionLabel: (code) => code == 'en' ? S.languageEn : S.languageRu,
            onSelected: (code) async {
              await LocaleService.setLanguage(
                code == 'en' ? AppLanguage.english : AppLanguage.russian,
              );
              if (mounted) setState(() {});
            },
          ),
          const SizedBox(height: V2Spacing.sm),
          V2ActionSetting(
            title: S.mobImportExportTitle,
            action: S.mobOpenAction,
            onTap: () => showMobileImportExportDialog(context),
          ),
          if (widget.onGuide != null) ...[
            const SizedBox(height: V2Spacing.sm),
            V2SettingRow(
              title: S.mobGuideTitle,
              subtitle: S.mobGuideSubtitle,
              onTap: widget.onGuide,
              trailing: const V2Chevron(),
            ),
          ],
          const SizedBox(height: V2Spacing.sm),
          V2SettingRow(
            title: S.mobAboutTitle,
            onTap: widget.onAbout,
            trailing: const V2Chevron(),
          ),
          const SizedBox(height: V2Spacing.xl),
          Text(
            S.mobDesignBy,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: V2Fonts.accent,
              color: c.textMuted,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionAccountCard({
    required V2ColorScheme c,
    required String provider,
    required String workMode,
    required bool isManualHash,
    required bool tunnelBusy,
  }) {
    final isGuest =
        provider == 'vk_workspace' || (provider == 'vk_calls' && isManualHash);
    final isWebTurn = provider == 'dion' || provider == 'max';
    final signedIn = isGuest
        ? true
        : (isWebTurn ? _hasWebTurnAccount : _hasToken);

    final String nick;
    if (isGuest) {
      nick = S.mobIncognitoNick;
    } else if (!signedIn) {
      nick = S.mobGuestNotSignedIn;
    } else if (isWebTurn) {
      nick = (_webTurnDisplayName ?? '').trim().isNotEmpty
          ? _webTurnDisplayName!.trim()
          : S.mobWebTurnSignedIn;
    } else {
      nick = (_vkDisplayName ?? '').trim().isNotEmpty
          ? _vkDisplayName!.trim()
          : S.mobWebTurnSignedIn;
    }

    final String? avatarUrl;
    if (isGuest || !signedIn) {
      avatarUrl = null;
    } else if (isWebTurn) {
      avatarUrl = _webTurnAvatarUrl;
    } else {
      avatarUrl = _vkAvatarUrl;
    }

    final providerTag = _providerLabel(provider);
    final busy = isWebTurn ? _webTurnLoginBusy : _vkLoginBusy;

    Widget buildAvatarFallback() {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: c.surfaceElevated,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: isGuest
            ? V2SvgIcon(svg: V2Icons.incognito, size: 22, color: c.textPrimary)
            : Icon(
                signedIn ? Icons.person_rounded : Icons.person_outline_rounded,
                size: 22,
                color: signedIn ? c.textPrimary : c.textMuted,
              ),
      );
    }

    final Widget avatar = (avatarUrl != null && avatarUrl.isNotEmpty)
        ? ClipOval(
            child: Image.network(
              avatarUrl,
              width: 44,
              height: 44,
              cacheWidth: 132,
              cacheHeight: 132,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => buildAvatarFallback(),
            ),
          )
        : buildAvatarFallback();

    return V2Card(
      color: c.bottomSurface,
      borderRadius: V2Radii.row,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          avatar,
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  nick,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: V2Fonts.display,
                    color: signedIn ? c.textPrimary : c.textSecondary,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '× $providerTag',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textMuted,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          if (!isGuest) ...[
            const SizedBox(width: 10),
            V2PillButton(
              text: signedIn ? S.mobWebTurnSignOut : S.mobWebTurnSignIn,
              style: signedIn ? V2PillStyle.outline : V2PillStyle.contrast,
              height: 38,
              horizontalPadding: 16,
              fontSize: 13,
              loading: busy,
              enabled: !busy && (!tunnelBusy || !signedIn),
              onPressed: () async {
                if (isWebTurn) {
                  if (signedIn) {
                    await AndroidWebTurn.removeAccount(provider);
                    await _refreshWebTurnAccount();
                  } else {
                    await _loginWebTurn(provider);
                  }
                } else {
                  if (signedIn) {
                    final removed = await showMobileVkLogoutDialog(context);
                    if (removed) await _refreshToken();
                  } else {
                    await _loginVk();
                  }
                }
              },
            ),
          ],
        ],
      ),
    );
  }
}
