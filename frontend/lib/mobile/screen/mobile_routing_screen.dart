// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/app_locale.dart';
import '../../models/app_settings.dart';
import '../../service/db.dart';
import '../modals/mobile_routing_modals.dart';
import '../widgets/v2_buttons.dart';
import '../widgets/v2_card.dart';
import '../widgets/v2_tokens.dart';
import '../widgets/v2_top_bar.dart';
import '../widgets/v2_top_blur.dart';

class MobileRoutingScreen extends StatefulWidget {
  const MobileRoutingScreen({
    super.key,
    required this.version,
    required this.onSettings,
    required this.onVersionClick,
  });

  final String version;
  final VoidCallback onSettings;
  final VoidCallback onVersionClick;

  @override
  State<MobileRoutingScreen> createState() => _MobileRoutingScreenState();
}

class _MobileRoutingScreenState extends State<MobileRoutingScreen> {
  AppSettings? _settings = DbService.cachedSettings;
  StreamSubscription<AppSettings?>? _sub;

  @override
  void initState() {
    super.initState();
    _loadInitial();
    _sub = DbService.watchSettings().listen((s) {
      if (mounted) setState(() => _settings = s);
    });
  }

  Future<void> _loadInitial() async {
    final settings = await DbService.getSettings();
    if (mounted) setState(() => _settings = settings);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  static int _countEntries(String raw) => raw
      .split(RegExp(r'[,;\s\n\r]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .length;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final s = _settings;
    final appWhite = s?.zAppWhitelist ?? false;
    final appCount = s == null
        ? 0
        : _countEntries(appWhite ? s.zWhitelistApps : s.zExcludedApps);
    final ipCount = s == null ? 0 : _countEntries(s.zDirectIps);
    final domainWhite = s?.zDomainWhitelist ?? false;
    final domainCount = s == null ? 0 : _countEntries(s.zDirectDomains);

    return V2ScrollHeaderScaffold(
      topBar: V2TopBar(
        version: widget.version,
        title: S.mobTabRouting,
        onSettings: widget.onSettings,
        onVersionClick: widget.onVersionClick,
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          V2Sizes.screenPadding,
          V2Sizes.topBarHeight + 8,
          V2Sizes.screenPadding,
          V2Spacing.xxl,
        ),
        children: [
          _RoutingCard(
            badge: 'APP',
            title: S.mobRoutingAppsTitle,
            countLabel: appWhite
                ? S.mobRoutingAppsCountWhite(appCount)
                : S.mobRoutingAppsCountBlack(appCount),
            onTap: () {
              if (s != null) showMobileAppsRoutingDialog(context, s);
            },
          ),
          const SizedBox(height: V2Spacing.sm),
          _RoutingCard(
            badge: 'IP',
            title: S.mobRoutingIpsTitle,
            countLabel: S.mobRoutingIpsCount(ipCount),
            onTap: () {
              if (s != null) showMobileIpsRoutingDialog(context, s);
            },
          ),
          const SizedBox(height: V2Spacing.sm),
          _RoutingCard(
            badge: 'DM',
            title: S.mobRoutingDomainsTitle,
            countLabel: domainWhite
                ? S.mobRoutingDomainsCountWhite(domainCount)
                : S.mobRoutingDomainsCountBlack(domainCount),
            onTap: () {
              if (s != null) showMobileDomainsRoutingDialog(context, s);
            },
          ),
          const SizedBox(height: V2Spacing.sm),
          V2Card(
            onTap: () {
              if (s != null) showMobileRulesTransferDialog(context, s);
            },
            color: c.bottomSurface,
            borderRadius: V2Radii.row,
            padding: const EdgeInsets.symmetric(
              horizontal: V2Spacing.lg,
              vertical: V2Spacing.md,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        S.mobRoutingImportExportTitle,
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
                        S.mobRoutingImportExportSub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.textMuted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const V2Chevron(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoutingCard extends StatelessWidget {
  const _RoutingCard({
    required this.badge,
    required this.title,
    required this.countLabel,
    required this.onTap,
  });

  final String badge;
  final String title;
  final String countLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return V2Card(
      onTap: onTap,
      color: c.bottomSurface,
      borderRadius: V2Radii.row,
      padding: const EdgeInsets.all(V2Spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: c.contrast,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  badge,
                  style: TextStyle(
                    color: c.onContrast,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: V2Spacing.md),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: V2Fonts.display,
                    color: c.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const V2Chevron(),
            ],
          ),
          const SizedBox(height: V2Spacing.xs),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              borderRadius: BorderRadius.circular(V2Radii.pill),
            ),
            child: Text(
              countLabel,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
