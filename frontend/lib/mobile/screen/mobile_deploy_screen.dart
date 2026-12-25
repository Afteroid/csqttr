// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/app_locale.dart';
import '../../service/connect.dart';
import '../../service/deploy_service.dart';
import '../modals/mobile_deploy_sheets.dart';
import '../modals/v2_dialog_container.dart';
import '../widgets/v2_animations.dart';
import '../widgets/v2_buttons.dart';
import '../widgets/v2_server_card.dart';
import '../widgets/v2_tokens.dart';
import '../widgets/v2_top_bar.dart';
import '../widgets/v2_top_blur.dart';
import 'mobile_server_detail_screen.dart';

class MobileDeployScreen extends StatefulWidget {
  const MobileDeployScreen({
    super.key,
    required this.version,
    required this.onSettings,
    required this.onVersionClick,
    this.onOpenServer,
  });

  final String version;
  final VoidCallback onSettings;
  final VoidCallback onVersionClick;
  final ValueChanged<String>? onOpenServer;

  @override
  State<MobileDeployScreen> createState() => _MobileDeployScreenState();
}

class _MobileDeployScreenState extends State<MobileDeployScreen> {
  final DeployService _deploy = DeployService();
  String _dismissedResult = '';

  @override
  void initState() {
    super.initState();
    _deploy.addListener(_onDeployChanged);
    unawaited(_deploy.init().then((_) => _deploy.maybeAutoInspectActive()));
  }

  @override
  void dispose() {
    _deploy.removeListener(_onDeployChanged);
    super.dispose();
  }

  void _onDeployChanged() {
    if (mounted) setState(() {});
  }

  bool get _tunnelRunning =>
      ConnectService().state == ConnectState.connected ||
      ConnectService().state == ConnectState.connecting;

  Future<void> _openAddServerSheet() async {
    if (_deploy.actionsBusy) return;
    if (_deploy.servers.isNotEmpty && _tunnelRunning) {
      showMobileToast(context, S.mobDeployStopTunnelToast, isError: true);
      return;
    }
    final working = DeployServerConfig(
      id: DeployService.newUuid(),
      secretPathUuid: DeployService.newRandomUuid(),
    );
    final res = await showMobileServerConfigSheet(
      context,
      server: working,
      connectionOnly: true,
      isDeploying: _deploy.isDeploying,
      hasSshKeys: () => working.sshPrivateKey.trim().isNotEmpty,
      onOpenSshKeys: () => _openSshKeysFor(working),
      onOpenSecrets: () {},
    );
    if (res == null || !mounted || res.deleteRequested) return;
    working
      ..name = res.name
      ..host = res.host
      ..sshLogin = res.sshLogin
      ..sshPassword = res.sshPassword
      ..sshPort = res.sshPort
      ..sshKeysMode = res.sshKeysMode;
    final saved = await _deploy.saveServer(working);
    if (!mounted) return;
    showMobileToast(context, S.mobDeploySavedToast);
    if (saved.host.trim().isNotEmpty && saved.sshAuthReady) {
      unawaited(_deploy.inspectServer(saved));
    }
  }

  Future<void> _openSshKeysFor(DeployServerConfig server) async {
    final res = await showMobileSshKeysDialog(
      context,
      initialPrivateKey: server.sshPrivateKey,
      initialPassphrase: server.sshKeyPassphrase,
      initialCertificate: server.sshCertificate,
    );
    if (res == null) return;
    server
      ..sshPrivateKey = res.privateKey
      ..sshKeyPassphrase = res.passphrase
      ..sshCertificate = res.certificate;
  }

  Future<void> _openServer(DeployServerConfig server) async {
    if (_deploy.activeServerId != server.id && !_tunnelRunning) {
      await _deploy.selectServer(server.id);
      unawaited(_deploy.maybeAutoInspectActive());
    }
    if (!mounted) return;
    if (widget.onOpenServer != null) {
      widget.onOpenServer!(server.id);
      return;
    }
    final colors = V2ThemeScope.of(context);
    final isDark = V2ThemeScope.isDarkOf(context);
    await Navigator.of(context).push<void>(
      V2Animations.pageRoute<void>(
        builder: (navCtx) => V2ThemeScope(
          colors: colors,
          isDark: isDark,
          child: Scaffold(
            backgroundColor: colors.background,
            body: SafeArea(
              child: MobileServerDetailScreen(
                serverId: server.id,
                appVersion: widget.version,
                onBack: () => Navigator.of(navCtx).pop(),
                onSettings: () {
                  Navigator.of(navCtx).pop();
                  widget.onSettings();
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final allServers = _deploy.servers;
    final busy = _deploy.actionsBusy;

    final topBar = V2TopBar(
      version: widget.version,
      title: S.mobDeployTopTitle,
      onSettings: widget.onSettings,
      onVersionClick: widget.onVersionClick,
    );

    if (allServers.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: V2Sizes.screenPadding),
        child: Column(
          children: [
            topBar,
            Expanded(child: _buildEmptyState(c)),
          ],
        ),
      );
    }

    final showResult =
        !_deploy.isDeploying &&
        _deploy.lastResult.isNotEmpty &&
        _deploy.lastResult != _dismissedResult;

    return V2ScrollHeaderScaffold(
      topBar: topBar,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          V2Sizes.screenPadding,
          V2Sizes.topBarHeight + 8,
          V2Sizes.screenPadding,
          V2Spacing.xxl,
        ),
        children: [
          for (var i = 0; i < allServers.length; i++) ...[
            if (i > 0) const SizedBox(height: V2Spacing.sm),
            V2ServerCard(
              server: allServers[i],
              onTap: () => unawaited(_openServer(allServers[i])),
            ),
          ],
          if (_deploy.isDeploying) ...[
            const SizedBox(height: V2Spacing.sm),
            DeployProgressCard(deploy: _deploy),
          ],
          if (showResult) ...[
            const SizedBox(height: V2Spacing.sm),
            DeployResultCard(
              result: _deploy.lastResult,
              onDismiss: () {
                setState(() => _dismissedResult = _deploy.lastResult);
                unawaited(_deploy.clearResult());
              },
            ),
          ],
          const SizedBox(height: V2Spacing.md),
          V2PillButton(
            text: S.mobDeployAddServer,
            icon: Icons.add_rounded,
            style: V2PillStyle.outline,
            height: 50,
            enabled: !busy,
            onPressed: _openAddServerSheet,
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(V2ColorScheme c) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(Icons.dns_outlined, size: 32, color: c.textPrimary),
            ),
            const SizedBox(height: 16),
            Text(
              S.mobDeployNoServersTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: V2Fonts.display,
                color: c.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              S.mobDeployNoServersSub,
              textAlign: TextAlign.center,
              style: TextStyle(color: c.textMuted, fontSize: 14),
            ),
            const SizedBox(height: 20),
            V2PillButton(
              text: S.mobDeployAddServer,
              icon: Icons.add_rounded,
              style: V2PillStyle.contrast,
              height: 54,
              horizontalPadding: 24,
              fontSize: 15,
              onPressed: _openAddServerSheet,
            ),
          ],
        ),
      ),
    );
  }
}
