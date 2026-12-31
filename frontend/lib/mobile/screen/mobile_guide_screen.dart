// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:io';

import 'package:flutter/material.dart';

import '../../l10n/app_locale.dart';
import '../../service/connect.dart';
import '../../service/db.dart';
import '../modals/v2_dialog_container.dart';
import '../widgets/v2_buttons.dart';
import '../widgets/v2_tokens.dart';
import '../widgets/v2_top_bar.dart';
import '../widgets/v2_top_blur.dart';

class MobileGuideScreen extends StatefulWidget {
  const MobileGuideScreen({super.key, required this.onBack});

  final VoidCallback onBack;

  @override
  State<MobileGuideScreen> createState() => _MobileGuideScreenState();
}

class _MobileGuideScreenState extends State<MobileGuideScreen> {
  late String _selectedProvider;
  late String _activeProvider;

  @override
  void initState() {
    super.initState();
    final current = DbService.cachedSettings?.zzProvider ?? 'vk_calls';
    _activeProvider = current;
    _selectedProvider = current;
  }

  List<String> get _providers => Platform.isAndroid
      ? const ['vk_calls', 'vk_workspace', 'dion', 'max']
      : const ['vk_calls', 'vk_workspace'];

  String _providerLabel(String provider) => switch (provider) {
    'vk_workspace' => S.mobProviderVkWorkspace,
    'dion' => S.mobProviderDion,
    'max' => S.mobProviderMax,
    _ => S.mobProviderVkCalls,
  };

  String _providerBadge(String provider) => switch (provider) {
    'vk_workspace' => S.mobGuideBadgeGuest,
    'dion' => S.mobGuideBadgeAuth,
    'max' => S.mobGuideBadgeAuthAndChat,
    _ => S.mobGuideBadgeAuthOrLink,
  };

  String _providerSummary(String provider) => switch (provider) {
    'vk_workspace' => S.mobGuideVkWorkspaceSummary,
    'dion' => S.mobGuideDionSummary,
    'max' => S.mobGuideMaxSummary,
    _ => S.mobGuideVkCallsSummary,
  };

  List<({String title, String body})> _providerSteps(
    String provider,
  ) => switch (provider) {
    'vk_workspace' => [
      (
        title: S.mobGuideVkWorkspaceStep1Title,
        body: S.mobGuideVkWorkspaceStep1Body,
      ),
      (
        title: S.mobGuideVkWorkspaceStep2Title,
        body: S.mobGuideVkWorkspaceStep2Body,
      ),
    ],
    'dion' => [
      (title: S.mobGuideDionStep1Title, body: S.mobGuideDionStep1Body),
      (title: S.mobGuideDionStep2Title, body: S.mobGuideDionStep2Body),
    ],
    'max' => [
      (title: S.mobGuideMaxStep1Title, body: S.mobGuideMaxStep1Body),
      (title: S.mobGuideMaxStep2Title, body: S.mobGuideMaxStep2Body),
      (title: S.mobGuideMaxStep3Title, body: S.mobGuideMaxStep3Body),
    ],
    _ => [
      (title: S.mobGuideVkCallsStep1Title, body: S.mobGuideVkCallsStep1Body),
      (title: S.mobGuideVkCallsStep2Title, body: S.mobGuideVkCallsStep2Body),
      (title: S.mobGuideVkCallsStep3Title, body: S.mobGuideVkCallsStep3Body),
      (title: S.mobGuideVkCallsStep4Title, body: S.mobGuideVkCallsStep4Body),
    ],
  };

  Future<void> _selectCurrentService() async {
    if (ConnectService().state != ConnectState.disconnected) {
      showMobileToast(context, S.mobStopTunnelFirst, isError: true);
      return;
    }
    await DbService.updateSettings((s) => s..zzProvider = _selectedProvider);
    if (!mounted) return;
    setState(() => _activeProvider = _selectedProvider);
    showMobileToast(
      context,
      S.mobGuideSelectedToast(_providerLabel(_selectedProvider)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final steps = _providerSteps(_selectedProvider);
    final isCurrent = _activeProvider == _selectedProvider;

    return V2ScrollHeaderScaffold(
      topBar: V2TopBar(onBack: widget.onBack, title: S.mobGuideTitle),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          V2Sizes.screenPadding,
          V2Sizes.topBarHeight + 8,
          V2Sizes.screenPadding,
          V2Spacing.xxl,
        ),
        children: [
          Container(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.outline, width: 1)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < _providers.length; i++) ...[
                    if (i > 0) const SizedBox(width: 20),
                    _ServiceTab(
                      label: _providerLabel(_providers[i]),
                      selected: _providers[i] == _selectedProvider,
                      onTap: () =>
                          setState(() => _selectedProvider = _providers[i]),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: V2Spacing.lg),
          Text(
            _providerLabel(_selectedProvider),
            style: TextStyle(
              fontFamily: V2Fonts.display,
              color: c.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _providerBadge(_selectedProvider),
            style: TextStyle(
              color: c.textMuted,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: V2Spacing.sm),
          Text(
            _providerSummary(_selectedProvider),
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 14,
              height: 1.55,
            ),
          ),
          const SizedBox(height: V2Spacing.lg),
          Divider(height: 1, thickness: 1, color: c.outline),
          const SizedBox(height: V2Spacing.lg),
          for (var i = 0; i < steps.length; i++) ...[
            if (i > 0) const SizedBox(height: V2Spacing.lg),
            Text(
              '${i + 1}. ${steps[i].title}',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              steps[i].body,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 13.5,
                height: 1.55,
              ),
            ),
          ],
          const SizedBox(height: V2Spacing.xl),
          V2PillButton(
            text: isCurrent
                ? S.mobGuideAlreadySelected
                : S.mobGuideSelectService,
            icon: isCurrent ? Icons.check_rounded : Icons.swap_horiz_rounded,
            style: isCurrent ? V2PillStyle.outline : V2PillStyle.contrast,
            enabled: !isCurrent,
            height: 50,
            onPressed: _selectCurrentService,
          ),
        ],
      ),
    );
  }
}

class _ServiceTab extends StatelessWidget {
  const _ServiceTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.only(bottom: 10, top: 4),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? c.textPrimary : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? c.textPrimary : c.textMuted,
            fontSize: 14,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
