// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_locale.dart';
import '../../service/browser.dart';
import '../../service/deploy_planner.dart';
import '../../service/deploy_service.dart';
import '../modals/mobile_deploy_sheets.dart';
import '../modals/v2_dialog_container.dart';
import '../widgets/v2_buttons.dart';
import '../widgets/v2_card.dart';
import '../widgets/v2_server_card.dart';
import '../widgets/v2_setting_row.dart';
import '../widgets/v2_text_field.dart';
import '../widgets/v2_tokens.dart';
import '../widgets/v2_top_bar.dart';
import '../widgets/v2_top_blur.dart';

class MobileServerDetailScreen extends StatefulWidget {
  const MobileServerDetailScreen({
    super.key,
    required this.serverId,
    required this.appVersion,
    required this.onBack,
    required this.onSettings,
    this.onGoToConnection,
  });

  final String serverId;
  final String appVersion;
  final VoidCallback onBack;
  final VoidCallback onSettings;
  final VoidCallback? onGoToConnection;

  @override
  State<MobileServerDetailScreen> createState() =>
      _MobileServerDetailScreenState();
}

class _MobileServerDetailScreenState extends State<MobileServerDetailScreen> {
  final DeployService _deploy = DeployService();

  late final TextEditingController _nameCtrl;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _loginCtrl;
  late final TextEditingController _passCtrl;
  late final TextEditingController _sshPortCtrl;
  bool _sshKeysMode = false;
  bool _credsExpanded = true;
  bool _showFormErrors = false;
  bool _panelCredsVisible = false;
  bool _opBusy = false;
  String _dismissedResult = '';
  DeployServerConfig? _lastKnownServer;

  bool _hasCredentials(DeployServerConfig s) =>
      s.host.trim().isNotEmpty && s.sshAuthReady;

  DeployServerConfig? get _server {
    for (final s in _deploy.servers) {
      if (s.id == widget.serverId) {
        _lastKnownServer = s;
        return s;
      }
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final s = _server;
    _nameCtrl = TextEditingController(text: s?.name ?? '');
    _hostCtrl = TextEditingController(text: s?.host ?? '');
    _loginCtrl = TextEditingController(text: s?.sshLogin ?? 'root');
    _passCtrl = TextEditingController(text: s?.sshPassword ?? '');
    _sshPortCtrl = TextEditingController(
      text: (s == null || s.host.isEmpty) ? '' : s.sshPort.toString(),
    );
    _sshKeysMode = s?.sshKeysMode ?? false;
    _credsExpanded = s == null || !_hasCredentials(s);
    _deploy.addListener(_onDeployChanged);
  }

  @override
  void dispose() {
    _deploy.removeListener(_onDeployChanged);
    _nameCtrl.dispose();
    _hostCtrl.dispose();
    _loginCtrl.dispose();
    _passCtrl.dispose();
    _sshPortCtrl.dispose();
    super.dispose();
  }

  void _onDeployChanged() {
    if (mounted) setState(() {});
  }

  String _cleanVersion(String raw, {bool fallbackDash = true}) {
    final comp = comparableServerVersion(raw);
    if (comp.isNotEmpty) return comp;
    final stripped = raw
        .replaceFirst(
          RegExp(r'^(?:csqttr|csqtt|focsq)\s*', caseSensitive: false),
          '',
        )
        .replaceFirst(RegExp(r'^[vV]\s*([vV]\s*)?'), '')
        .trim();
    if (stripped.isNotEmpty) return stripped;
    return fallbackDash ? '—' : '';
  }

  bool _hasUnsavedChanges(DeployServerConfig s) {
    final portVal =
        int.tryParse(_sshPortCtrl.text.trim()) ?? DeployDefaults.defaultSshPort;
    return _nameCtrl.text.trim() != s.name.trim() ||
        _hostCtrl.text.trim() != s.host.trim() ||
        _loginCtrl.text.trim() != s.sshLogin.trim() ||
        sanitizeSshPassword(_passCtrl.text) != s.sshPassword ||
        portVal != s.sshPort ||
        _sshKeysMode != s.sshKeysMode;
  }

  Future<bool> _saveInlineConfig(DeployServerConfig server) async {
    final host = _hostCtrl.text.trim();
    final login = _loginCtrl.text.trim();
    final pass = sanitizeSshPassword(_passCtrl.text);
    final portText = _sshPortCtrl.text.trim();
    final hasKey = server.sshPrivateKey.trim().isNotEmpty;

    final hostInvalid = host.isEmpty;
    final loginInvalid = login.isEmpty;
    final passInvalid = !_sshKeysMode && pass.isEmpty;
    final keysInvalid = _sshKeysMode && !hasKey;
    final portInvalid = portText.isNotEmpty && !isValidDeployPort(portText);

    if (hostInvalid ||
        loginInvalid ||
        passInvalid ||
        keysInvalid ||
        portInvalid) {
      setState(() => _showFormErrors = true);
      if (hostInvalid) {
        showMobileToast(context, S.mobDeployErrNoHost, isError: true);
      } else if (passInvalid || keysInvalid || loginInvalid) {
        showMobileToast(context, S.mobDeployErrNoSsh, isError: true);
      } else if (portInvalid) {
        showMobileToast(context, S.mobDeployErrBadPorts, isError: true);
      }
      return false;
    }

    final wasNewHost = server.host.trim() != host;
    server
      ..name = _nameCtrl.text.trim()
      ..host = host
      ..sshLogin = login
      ..sshPassword = pass
      ..sshPort = int.tryParse(portText) ?? DeployDefaults.defaultSshPort
      ..sshKeysMode = _sshKeysMode;
    final saved = await _deploy.saveServer(server);
    if (!mounted) return true;
    setState(() {
      _showFormErrors = false;
      _credsExpanded = false;
    });
    showMobileToast(context, S.mobDeploySavedToast);
    if (wasNewHost && saved.host.trim().isNotEmpty && saved.sshAuthReady) {
      unawaited(_inspectServer(saved, silent: false));
    }
    return true;
  }

  Future<void> _openSshKeys(DeployServerConfig server) async {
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
    await _deploy.saveServer(server);
  }

  bool _hasWebPanel(
    DeployServerConfig server,
    ServerInspectionResult? inspection,
  ) => server.webPanelEnabled && (inspection?.panelEnabled ?? true);

  Future<void> _openSecrets(
    DeployServerConfig server, {
    bool? showWebCreds,
  }) async {
    final inspection =
        _deploy.liveInspectionFor(server.id) ?? server.lastInspection;
    final showWeb = showWebCreds ?? _hasWebPanel(server, inspection);
    final remoteFuture =
        (showWeb && server.host.trim().isNotEmpty && server.sshAuthReady)
        ? _deploy.readPanelCredentials(server)
        : null;
    final res = await showMobileDeploySecretsDialog(
      context,
      initialMainPass: server.mainPassword,
      initialWebLogin: server.webLogin,
      initialWebPass: server.webPass,
      showWebCreds: showWeb,
      remoteWebCredsFuture: remoteFuture,
    );
    if (res == null) return;
    server.mainPassword = res.mainPass;
    if (showWeb) {
      server
        ..webLogin = res.webLogin
        ..webPass = res.webPass;
    }
    await _deploy.saveServer(server);
  }

  Future<bool> _ensureSavedAndValid(DeployServerConfig server) async {
    if (_hasUnsavedChanges(server)) {
      return _saveInlineConfig(server);
    }
    if (server.host.trim().isEmpty) {
      setState(() => _showFormErrors = true);
      showMobileToast(context, S.mobDeployErrNoHost, isError: true);
      return false;
    }
    if (!server.sshAuthReady) {
      setState(() => _showFormErrors = true);
      showMobileToast(context, S.mobDeployErrNoSsh, isError: true);
      return false;
    }
    return true;
  }

  Future<void> _inspectServer(
    DeployServerConfig server, {
    required bool silent,
  }) async {
    if (_deploy.actionsBusy) return;
    final res = await _deploy.inspectServer(server);
    if (!mounted || res == null || silent) return;
    if (res.isSuccess) {
      final panelNote = res.panelAvailable
          ? S.mobDeployWebPanel
          : S.mobDeployPanelUnavailable;
      showMobileToast(context, 'VPS: ${res.message}, $panelNote');
    } else {
      showMobileToast(
        context,
        S.mobDeployConnectFailed(res.message),
        isError: true,
      );
    }
  }

  Future<void> _startDeployFlow(
    DeployServerConfig server,
    DeployActionMode mode,
  ) async {
    if (_deploy.actionsBusy) return;
    if (!await _ensureSavedAndValid(server)) return;

    final bundled = comparableServerVersion(_deploy.bundledVersion);
    final known = _cleanVersion(
      (_deploy.liveInspectionFor(server.id) ?? server.lastInspection)
              ?.installedVersion ??
          '',
      fallbackDash: false,
    );
    if (mode == DeployActionMode.update &&
        known.isNotEmpty &&
        bundled.isNotEmpty &&
        isNewerServerVersion(bundled, known)) {
      if (!mounted) return;
      showMobileToast(
        context,
        S.mobDeployServerNewerToast(known, bundled),
        isError: true,
      );
      return;
    }

    ServerInventory inventory;
    try {
      inventory = await _deploy.checkInventory(server);
    } catch (e) {
      if (mounted) {
        showMobileToast(
          context,
          S.mobDeployCheckFailToast(e.toString()),
          isError: true,
        );
      }
      return;
    }
    if (!mounted) return;

    if (mode == DeployActionMode.reinstall) {
      await _handleReinstallPlan(server, inventory, bundled);
      return;
    }

    final plan = planDeploy(
      inventory: inventory,
      manualPorts: server.manualPorts
          ? (peer: server.peerPort, web: server.webPort)
          : null,
      profilePeerPort: server.peerPort,
      dockerInstall: server.dockerInstall,
      appVersion: bundled.isNotEmpty ? bundled : widget.appVersion,
    );

    final installedVer = comparableServerVersion(
      inventory.servers
              .cast<FoundServer?>()
              .firstWhere(
                (s) =>
                    s != null &&
                    s.installed &&
                    (s.place == ServerPlace.standard ||
                        s.place == ServerPlace.side),
                orElse: () => null,
              )
              ?.version ??
          '',
    );
    final isDowngrade =
        installedVer.isNotEmpty &&
        bundled.isNotEmpty &&
        isNewerServerVersion(bundled, installedVer);

    if (mode == DeployActionMode.update && isDowngrade) {
      showMobileToast(
        context,
        S.mobDeployServerNewerToast(installedVer, bundled),
        isError: true,
      );
      return;
    }

    final isSameVersion =
        installedVer.isNotEmpty &&
        bundled.isNotEmpty &&
        installedVer == bundled;
    var adjusted = plan;
    if (isSameVersion) {
      adjusted = plan.copyWith(
        actions: plan.actions
            .map(
              (a) => a.kind == PlanKind.update
                  ? a.copyWith(
                      title: S.mobDeployMenuReinstall,
                      detail: S.mobDeployPlanReinstallBinaryDetail(
                        installedVer,
                      ),
                    )
                  : a,
            )
            .toList(),
      );
    }
    if (isDowngrade) {
      adjusted = adjusted.copyWith(
        actions: adjusted.actions
            .where((a) => a.kind != PlanKind.update)
            .toList(),
        notes: {
          ...adjusted.notes,
          S.mobDeployPlanDowngradeNote(bundled, installedVer),
        }.toList(),
      );
    }

    final chosen = await showMobileDeployPlanSheet(
      context,
      host: server.host,
      plan: adjusted,
      profilePeerPort: server.peerPort,
    );
    if (chosen == null || !mounted) return;
    await _executePlanAction(server, inventory, chosen);
  }

  Future<void> _handleReinstallPlan(
    DeployServerConfig server,
    ServerInventory inventory,
    String bundled,
  ) async {
    if (inventory.servers.any((s) => s.place == ServerPlace.panel)) {
      showMobileToast(context, S.mobDeployPanelManagedToast, isError: true);
      return;
    }
    final foreignRunning = inventory.servers.any(
      (s) => s.place == ServerPlace.other && s.installed,
    );
    final candidates = inventory.servers
        .where(
          (s) =>
              s.installed &&
              (s.place == ServerPlace.side ||
                  (s.place == ServerPlace.standard && !foreignRunning)),
        )
        .toList();
    if (candidates.isEmpty) {
      final blocked =
          foreignRunning &&
          inventory.servers.any(
            (s) => s.place == ServerPlace.standard && s.installed,
          );
      showMobileToast(
        context,
        blocked
            ? S.mobDeployForeignBlockedToast
            : S.mobDeployNoInstallFoundToast,
        isError: true,
      );
      return;
    }

    PlanAction toAction(FoundServer srv) {
      final peer = srv.peerPortOrDefault;
      final web =
          srv.webPort ??
          (srv.place == ServerPlace.side
              ? DeployDefaults.defaultSideWebPort
              : DeployDefaults.defaultWebPort);
      return PlanAction(
        kind: PlanKind.replace,
        instance: srv.deployInstance,
        peerPort: peer,
        webPort: web,
        title: srv.place == ServerPlace.side
            ? S.mobDeployPlanReinstallPort(peer)
            : S.mobDeployMenuReinstall,
        detail: S.mobDeployReinstallActionDetail(
          srv.version ?? '',
          bundled,
          peer,
        ),
      );
    }

    PlanAction? chosen;
    if (candidates.length == 1) {
      chosen = toAction(candidates.single);
    } else {
      final actions =
          (candidates..sort((a, b) => a.place.index.compareTo(b.place.index)))
              .map(toAction)
              .toList();
      chosen = await showMobileDeployPlanSheet(
        context,
        host: server.host,
        plan: DeployPlan(
          servers: inventory.servers,
          actions: actions,
          notes: const [],
        ),
        profilePeerPort: server.peerPort,
      );
    }
    if (chosen == null || !mounted) return;
    await _executePlanAction(server, inventory, chosen);
  }

  Future<void> _executePlanAction(
    DeployServerConfig server,
    ServerInventory inventory,
    PlanAction action,
  ) async {
    if (action.kind == PlanKind.replace) {
      final ok = await showMobileUninstallConfirmDialog(
        context,
        title: S.mobDeployReinstallConfirmTitle(false),
        description: action.detail,
        confirmLabel: S.mobDeployMenuReinstall,
      );
      if (!ok || !mounted) return;
      await _launchDeploy(
        server: server,
        mode: DeployActionMode.reinstall,
        instance: action.instance,
        peerPort: action.peerPort,
        webPort: action.webPort,
        dockerInstall: server.dockerInstall,
      );
      return;
    }

    if (action.kind == PlanKind.update) {
      await _launchDeploy(
        server: server,
        mode: DeployActionMode.update,
        instance: action.instance,
        peerPort: action.peerPort,
        webPort: action.webPort,
        dockerInstall: server.dockerInstall,
      );
      return;
    }

    final place = action.instance == DeployInstance.main
        ? ServerPlace.standard
        : ServerPlace.side;
    final existingRuntime = inventory.servers
        .cast<FoundServer?>()
        .firstWhere(
          (s) => s != null && s.installed && s.place == place,
          orElse: () => null,
        )
        ?.runtime;
    var docker = server.dockerInstall;
    if (existingRuntime == 'docker') docker = true;
    if (existingRuntime == 'systemd' || existingRuntime == 'process') {
      docker = false;
    }

    final opts = await showMobileDeployOptionsSheet(
      context,
      mode: DeployActionMode.install,
      host: server.host,
      sshPort: server.manualPorts
          ? server.sshPort
          : DeployDefaults.defaultSshPort,
      initialPeerPort: action.peerPort,
      initialWebPort: action.webPort,
      initialManualPorts:
          server.manualPorts ||
          action.peerPort != DeployDefaults.defaultPeerPort ||
          action.webPort != DeployDefaults.defaultWebPort,
      initialDockerInstall: docker,
      initialWebPanelEnabled: server.webPanelEnabled,
      isMainPassReady: () => isValidTunnelPassword16(server.mainPassword),
      isWebCredsReady: () =>
          isValidAlphaNumSecret(server.webLogin) &&
          isValidAlphaNumSecret(server.webPass),
      onOpenSecrets: (webPanelEnabled) =>
          _openSecrets(server, showWebCreds: webPanelEnabled),
      onOpenDockerInfo: () => showMobileDockerInfoDialog(context),
    );
    if (opts == null || !mounted) return;
    server
      ..manualPorts = opts.manualPorts
      ..peerPort = opts.peerPort
      ..webPort = opts.webPort
      ..dockerInstall = opts.dockerInstall
      ..webPanelEnabled = opts.webPanelEnabled;
    await _deploy.saveServer(server);
    if (!mounted) return;
    await _launchDeploy(
      server: server,
      mode: DeployActionMode.install,
      instance: action.instance,
      peerPort: opts.peerPort,
      webPort: opts.webPort,
      dockerInstall: opts.dockerInstall,
      enableWebPanel: opts.webPanelEnabled,
    );
  }

  Future<void> _launchDeploy({
    required DeployServerConfig server,
    required DeployActionMode mode,
    required DeployInstance instance,
    required int peerPort,
    required int webPort,
    required bool dockerInstall,
    bool? enableWebPanel,
  }) async {
    final useWebPanel = enableWebPanel ?? server.webPanelEnabled;
    final webCredsMissing =
        useWebPanel &&
        (!isValidAlphaNumSecret(server.webLogin) ||
            !isValidAlphaNumSecret(server.webPass));
    if (mode != DeployActionMode.update &&
        (!isValidTunnelPassword16(server.mainPassword) || webCredsMissing)) {
      await _openSecrets(server, showWebCreds: useWebPanel);
      if (!mounted) return;
      final stillMissingWeb =
          useWebPanel &&
          (!isValidAlphaNumSecret(server.webLogin) ||
              !isValidAlphaNumSecret(server.webPass));
      if (!isValidTunnelPassword16(server.mainPassword) || stillMissingWeb) {
        return;
      }
    }
    _dismissedResult = '';
    final res = await _deploy.runDeploy(
      server: server,
      mode: mode,
      instance: instance,
      peerPort: peerPort,
      webPort: webPort,
      installInDocker: dockerInstall,
      mainPass: server.mainPassword,
      webLogin: server.webLogin,
      webPass: server.webPass,
      enableWebPanel: useWebPanel,
    );
    if (!mounted) return;
    if (res.success) {
      showMobileToast(context, S.mobDeployDoneTitle);
    } else if (res.result.isNotEmpty) {
      showMobileToast(context, res.result, isError: true);
    }
  }

  Future<void> _startUninstallFlow(DeployServerConfig server) async {
    if (_deploy.actionsBusy) return;
    if (!await _ensureSavedAndValid(server)) return;
    ServerInventory inventory;
    try {
      inventory = await _deploy.checkInventory(server);
    } catch (e) {
      if (mounted) {
        showMobileToast(
          context,
          S.mobDeployCheckFailToast(e.toString()),
          isError: true,
        );
      }
      return;
    }
    if (!mounted) return;

    final removable = removableServers(inventory);
    final notes = removalNotes(inventory);
    if (removable.isEmpty) {
      showMobileToast(
        context,
        notes.isNotEmpty ? notes.first : S.mobDeployRemovalNothing,
        isError: true,
      );
      return;
    }

    final FoundServer chosen;
    if (removable.length == 1 && notes.isEmpty) {
      chosen = removable.first;
    } else {
      final picked = await showMobileServerRemovalSheet(
        context,
        host: server.host,
        servers: removable,
        notes: notes,
      );
      if (picked == null || !mounted) return;
      chosen = picked;
    }

    final confirmed = await showMobileUninstallConfirmDialog(
      context,
      title: S.mobDeployReinstallConfirmTitle(true),
      description: S.mobDeployUninstallConfirmBody(
        chosen.peerPortOrDefault,
        chosen.name,
      ),
      confirmLabel: S.delete,
    );
    if (!confirmed || !mounted) return;

    _dismissedResult = '';
    final res = await _deploy.runUninstall(server: server, target: chosen);
    if (!mounted) return;
    if (res.success) {
      await _deploy.markUninstalled(server);
      if (mounted) showMobileToast(context, S.mobDeployUninstalledToast);
    } else if (res.result.isNotEmpty) {
      showMobileToast(context, res.result, isError: true);
    }
  }

  Future<void> _confirmDeleteFromApp(DeployServerConfig server) async {
    final ok = await showMobileDeployConfirmDialog(
      context,
      title: S.mobDeployDeleteAppTitle,
      subtitle: S.mobDeployDeleteAppSub,
      body: S.mobDeployDeleteAppBody,
      confirmLabel: S.delete,
      icon: Icons.delete_rounded,
    );
    if (!ok || !mounted) return;
    await _deploy.deleteServerFromApp(server.id);
    if (!mounted) return;
    showMobileToast(context, S.mobDeployDeletedAppToast);
    widget.onBack();
  }

  String _panelUrl(DeployServerConfig server) {
    final port = server.manualPorts
        ? server.webPort
        : DeployDefaults.defaultWebPort;
    final cleanPath = server.secretPathUuid.trim().replaceFirst(
      RegExp(r'^/+'),
      '',
    );
    final path = cleanPath.isNotEmpty ? '/$cleanPath' : '';
    return 'https://${server.host.trim()}:$port$path';
  }

  Future<void> _copyText(String text, String toast) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showMobileToast(context, toast);
  }

  Future<void> _handleMediaTap(DeployServerConfig server) async {
    if (_deploy.actionsBusy) return;
    final hasMedia = server.mediaPath.trim().isNotEmpty;
    if (!hasMedia) {
      final ok = await _deploy.pickServerMedia(server);
      if (!ok && mounted) {
        // User may have cancelled; only show error if file type unsupported isn't distinguishable, keep quiet on cancel.
      }
      return;
    }
    final action = await showV2Dialog<String>(
      context: context,
      builder: (ctx) {
        final c = V2ThemeScope.of(ctx);
        return V2DialogContainer(
          title: S.mobDeployMediaTitle,
          subtitle: S.mobDeployMediaSub,
          icon: Icons.perm_media_rounded,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              V2Card(
                onTap: () => Navigator.of(ctx).pop('pick'),
                color: c.field,
                borderRadius: V2Radii.row,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.photo_library_rounded,
                        size: 18,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        S.mobDeployMediaPick,
                        style: TextStyle(
                          fontFamily: V2Fonts.display,
                          color: c.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const V2Chevron(),
                  ],
                ),
              ),
              const SizedBox(height: V2Spacing.sm),
              V2Card(
                onTap: () => Navigator.of(ctx).pop('remove'),
                color: c.field,
                borderRadius: V2Radii.row,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                        color: V2Colors.dangerAction,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.delete_outline_rounded,
                        size: 18,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        S.mobDeployMediaRemove,
                        style: TextStyle(
                          fontFamily: V2Fonts.display,
                          color: c.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const V2Chevron(),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    if (action == 'pick') {
      await _deploy.pickServerMedia(server);
    } else if (action == 'remove') {
      await _deploy.clearServerMedia(server);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final server = _server ?? _lastKnownServer;
    if (server == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: V2Sizes.screenPadding),
        child: Column(
          children: [
            V2TopBar(
              onBack: widget.onBack,
              title: S.mobDeployTopTitle,
              onSettings: widget.onSettings,
            ),
            const Spacer(),
          ],
        ),
      );
    }

    final busy = _deploy.actionsBusy || _opBusy;
    final credsReady = _hasCredentials(server);
    final inspection =
        _deploy.liveInspectionFor(server.id) ?? server.lastInspection;
    final bundled = _cleanVersion(_deploy.bundledVersion, fallbackDash: false);
    final knownVer = _cleanVersion(
      (inspection != null && inspection.isSuccess)
          ? inspection.installedVersion
          : '',
      fallbackDash: false,
    );
    final updateAvailable =
        server.deployed &&
        knownVer.isNotEmpty &&
        bundled.isNotEmpty &&
        isNewerServerVersion(knownVer, bundled);
    final showResult =
        !_deploy.isDeploying &&
        _deploy.lastResult.isNotEmpty &&
        _deploy.lastResult != _dismissedResult;

    return V2ScrollHeaderScaffold(
      topBar: V2TopBar(
        onBack: widget.onBack,
        title: S.mobDeployTopTitle,
        onSettings: widget.onSettings,
      ),
      child: ListView(
        scrollCacheExtent: const ScrollCacheExtent.pixels(600),
        padding: const EdgeInsets.fromLTRB(
          V2Sizes.screenPadding,
          V2Sizes.topBarHeight + 8,
          V2Sizes.screenPadding,
          V2Spacing.xxl,
        ),
        children: [
          RepaintBoundary(
            child: V2ServerCard(
              server: server,
              nameOverride: _nameCtrl.text,
              hostOverride: _hostCtrl.text,
              showMediaEditBadge: true,
              onMediaTap: () => unawaited(_handleMediaTap(server)),
              onTap: _hostCtrl.text.trim().isNotEmpty
                  ? () => _copyText(_hostCtrl.text.trim(), S.mobDeployIpCopied)
                  : null,
            ),
          ),
          const SizedBox(height: V2Spacing.lg),
          _buildCredentialsSection(c, server, busy, credsReady),
          if (credsReady) ...[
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
            const SizedBox(height: V2Spacing.lg),
            V2SettingsSection(S.mobDeployStateTitle),
            const SizedBox(height: V2Spacing.sm),
            _buildStatusCard(
              c: c,
              server: server,
              inspection: inspection,
              bundled: bundled,
              knownVer: knownVer,
              updateAvailable: updateAvailable,
              busy: busy,
            ),
            const SizedBox(height: V2Spacing.lg),
            V2SettingsSection(S.mobDeployManageSection),
            const SizedBox(height: V2Spacing.sm),
            _buildManagementSection(c, server, busy),
          ] else ...[
            const SizedBox(height: V2Spacing.md),
            V2SettingRow(
              title: S.mobDeployDeleteAppTitle,
              subtitle: S.mobDeployDeleteAppSub,
              enabled: !busy,
              trailing: Icon(
                Icons.delete_outline_rounded,
                color: c.error,
                size: 20,
              ),
              onTap: () => unawaited(_confirmDeleteFromApp(server)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCredentialsSection(
    V2ColorScheme c,
    DeployServerConfig server,
    bool busy,
    bool credsReady,
  ) {
    final hostLabel = server.host.trim();
    final portLabel = server.sshPort;
    final summary = credsReady
        ? '${server.sshLogin.trim()}@$hostLabel:$portLabel'
        : S.mobDeployCredsSummaryEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _credsExpanded = !_credsExpanded),
          child: Padding(
            padding: const EdgeInsets.only(left: 4, right: 4, top: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    S.mobDeployLoginDataSection.toUpperCase(),
                    style: TextStyle(
                      color: c.textMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                    ),
                  ),
                ),
                AnimatedRotation(
                  turns: _credsExpanded ? 0.5 : 0.0,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: c.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: V2Spacing.sm),
        if (!_credsExpanded)
          V2Card(
            onTap: () => setState(() => _credsExpanded = true),
            color: c.bottomSurface,
            borderRadius: V2Radii.row,
            padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: c.field,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.terminal_rounded,
                    size: 19,
                    color: credsReady ? c.textPrimary : c.textSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: credsReady ? c.textPrimary : c.textSecondary,
                      fontFamily: V2Fonts.unbounded,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          _buildCredentialsCard(c, server, busy),
      ],
    );
  }

  Widget _buildCredentialsCard(
    V2ColorScheme c,
    DeployServerConfig server,
    bool busy,
  ) {
    final host = _hostCtrl.text.trim();
    final login = _loginCtrl.text.trim();
    final pass = sanitizeSshPassword(_passCtrl.text);
    final portText = _sshPortCtrl.text.trim();
    final hasKey = server.sshPrivateKey.trim().isNotEmpty;
    final dirty = _hasUnsavedChanges(server);

    final hostErr = _showFormErrors && host.isEmpty;
    final loginErr = _showFormErrors && login.isEmpty;
    final passErr = _showFormErrors && !_sshKeysMode && pass.isEmpty;
    final keyErr = _showFormErrors && _sshKeysMode && !hasKey;
    final portErr =
        _showFormErrors && portText.isNotEmpty && !isValidDeployPort(portText);

    return V2Card(
      color: c.bottomSurface,
      borderRadius: V2Radii.card,
      padding: const EdgeInsets.all(V2Spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          V2TextField(
            controller: _nameCtrl,
            hint: S.mobDeployServerNameHint,
            enabled: !busy,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: V2Spacing.sm),
          Row(
            children: [
              Expanded(
                flex: 52,
                child: V2TextField(
                  controller: _hostCtrl,
                  hint: S.mobDeployHostHint,
                  enabled: !busy,
                  isError: hostErr,
                  keyboardType: TextInputType.url,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: V2Spacing.sm),
              Expanded(
                flex: 48,
                child: V2TextField(
                  controller: _loginCtrl,
                  hint: S.mobDeployLoginHint,
                  enabled: !busy,
                  isError: loginErr,
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: V2Spacing.sm),
          if (_sshKeysMode)
            V2PillButton(
              text: hasKey ? S.mobDeploySshKeySet : S.mobDeploySshKeyPick,
              icon: Icons.key_rounded,
              style: hasKey ? V2PillStyle.outline : V2PillStyle.contrast,
              height: 54,
              enabled: !busy,
              onPressed: () async {
                await _openSshKeys(server);
                if (mounted) setState(() {});
              },
            )
          else
            V2TextField(
              controller: _passCtrl,
              hint: S.mobDeploySshPassHint,
              enabled: !busy,
              isError: passErr,
              obscureText: true,
              onChanged: (_) => setState(() {}),
            ),
          if (keyErr) ...[
            const SizedBox(height: 6),
            Text(
              S.mobDeploySshKeyRequired,
              style: TextStyle(color: c.error, fontSize: 12),
            ),
          ],
          const SizedBox(height: V2Spacing.sm),
          V2Card(
            onTap: busy
                ? null
                : () => setState(() => _sshKeysMode = !_sshKeysMode),
            color: c.field,
            borderRadius: V2Radii.row,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    S.mobDeploySshKeysMode,
                    style: TextStyle(
                      color: busy ? c.textMuted : c.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                V2Switch(
                  checked: _sshKeysMode,
                  enabled: !busy,
                  onChanged: (v) => setState(() => _sshKeysMode = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: V2Spacing.sm),
          Row(
            children: [
              Expanded(
                child: V2TextField(
                  controller: _sshPortCtrl,
                  hint: S.mobDeploySshPortHint(DeployDefaults.defaultSshPort),
                  enabled: !busy,
                  isError: portErr,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(5),
                  ],
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: V2Spacing.sm),
              Expanded(
                child: V2PillButton(
                  text: S.mobDeployAuthBtn,
                  icon: Icons.lock_rounded,
                  style: V2PillStyle.outline,
                  height: 54,
                  enabled: !busy,
                  onPressed: () => unawaited(_openSecrets(server)),
                ),
              ),
            ],
          ),
          if (dirty) ...[
            const SizedBox(height: V2Spacing.md),
            V2PillButton(
              text: S.save,
              icon: Icons.check_rounded,
              style: V2PillStyle.contrast,
              height: 50,
              enabled: !busy,
              onPressed: () => unawaited(_saveInlineConfig(server)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusCard({
    required V2ColorScheme c,
    required DeployServerConfig server,
    required ServerInspectionResult? inspection,
    required String bundled,
    required String knownVer,
    required bool updateAvailable,
    required bool busy,
  }) {
    final versionText = knownVer.isNotEmpty
        ? knownVer
        : (server.deployed ? '—' : (bundled.isNotEmpty ? bundled : '—'));
    final hasWebPanel = _hasWebPanel(server, inspection);
    final panelAvailable =
        (inspection != null && inspection.isSuccess && inspection.isFresh)
        ? inspection.panelAvailable
        : null;
    final panelUnavailable =
        server.deployed && hasWebPanel && panelAvailable == false;

    final primaryText = _deploy.isDeploying
        ? S.mobDeployBtnDeploying
        : _deploy.isPlanning
        ? S.mobDeployBtnPlanning
        : _deploy.isInspecting
        ? S.mobDeployBtnInspecting
        : _deploy.isChangingSecretPath
        ? S.mobDeployBtnChangingPath
        : !server.deployed
        ? S.mobDeployBtnInstall
        : updateAvailable
        ? S.mobDeployBtnUpdateTo(bundled)
        : S.mobDeployBtnCheckServer;

    final primaryIcon = busy
        ? null
        : !server.deployed
        ? Icons.download_rounded
        : updateAvailable
        ? Icons.cloud_upload_rounded
        : Icons.refresh_rounded;

    return V2Card(
      color: c.bottomSurface,
      borderRadius: V2Radii.card,
      padding: const EdgeInsets.all(V2Spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _StatusBadge(
                label: server.deployed
                    ? S.mobDeployStatusDeployed
                    : S.mobDeployStatusNotDeployed,
                dotColor: server.deployed ? c.textPrimary : c.textMuted,
                active: server.deployed,
              ),
              _StatusBadge(label: 'v$versionText', active: true),
              if (server.deployed && hasWebPanel)
                _StatusBadge(
                  label: panelUnavailable
                      ? S.mobDeployPanelUnavailable
                      : S.mobDeployWebPanel,
                  icon: Icons.open_in_new_rounded,
                  active: !panelUnavailable,
                  onTap: () {
                    if (server.host.trim().isEmpty) {
                      showMobileToast(
                        context,
                        S.mobDeployErrNoHost,
                        isError: true,
                      );
                    } else if (panelUnavailable) {
                      showMobileToast(
                        context,
                        S.mobDeployPanelDownToast,
                        isError: true,
                      );
                    } else {
                      unawaited(UrlService.openInBrowser(_panelUrl(server)));
                    }
                  },
                  onLongPress: () {
                    if (server.host.trim().isNotEmpty) {
                      unawaited(
                        _copyText(_panelUrl(server), S.mobDeployLinkCopied),
                      );
                    }
                  },
                ),
            ],
          ),
          if (_deploy.isInspecting || inspection != null) ...[
            const SizedBox(height: V2Spacing.md),
            _buildInspectionDetails(c, server, inspection, bundled),
          ],
          const SizedBox(height: V2Spacing.md),
          V2PillButton(
            text: primaryText,
            icon: primaryIcon,
            loading: busy,
            enabled: !busy && _hostCtrl.text.trim().isNotEmpty,
            style: V2PillStyle.contrast,
            height: 52,
            fontSize: 14,
            onPressed: () async {
              if (!server.deployed) {
                await _startDeployFlow(server, DeployActionMode.install);
              } else if (updateAvailable) {
                await _startDeployFlow(server, DeployActionMode.update);
              } else if (await _ensureSavedAndValid(server)) {
                await _inspectServer(server, silent: false);
              }
            },
          ),
          if (server.deployed) ...[
            const SizedBox(height: V2Spacing.sm),
            Row(
              children: [
                Expanded(
                  child: V2PillButton(
                    text: (inspection?.serviceStatus == 'inactive')
                        ? S.mobDeployServiceStart
                        : S.mobDeployServiceStop,
                    icon: (inspection?.serviceStatus == 'inactive')
                        ? Icons.play_arrow_rounded
                        : Icons.stop_rounded,
                    style: V2PillStyle.outline,
                    height: 44,
                    fontSize: 13,
                    enabled: !busy,
                    onPressed: () => unawaited(
                      _runServiceControl(
                        server,
                        (inspection?.serviceStatus == 'inactive')
                            ? 'start'
                            : 'stop',
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: V2Spacing.sm),
                Expanded(
                  child: V2PillButton(
                    text: S.mobDeployServiceRestartShort,
                    icon: Icons.restart_alt_rounded,
                    style: V2PillStyle.outline,
                    height: 44,
                    fontSize: 13,
                    enabled: !busy,
                    onPressed: () =>
                        unawaited(_runServiceControl(server, 'restart')),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _runServiceControl(
    DeployServerConfig server,
    String action,
  ) async {
    if (!await _ensureSavedAndValid(server) || !mounted) return;
    setState(() => _opBusy = true);
    try {
      final res = await _deploy.controlService(server, action);
      if (mounted && res.message.isNotEmpty) {
        showMobileToast(context, res.message, isError: !res.success);
      }
    } finally {
      if (mounted) setState(() => _opBusy = false);
    }
  }

  static String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var v = bytes.toDouble();
    var idx = 0;
    while (v >= 1024 && idx < units.length - 1) {
      v /= 1024;
      idx++;
    }
    return idx == 0
        ? '${v.round()} ${units[idx]}'
        : '${v.toStringAsFixed(1)} ${units[idx]}';
  }

  static String _formatUptime(int seconds) {
    if (seconds <= 0) return '—';
    final d = seconds ~/ 86400;
    final h = (seconds % 86400) ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    if (d > 0) return '${d}d ${h}h';
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }

  static DateTime? _parseOpenSslDate(String raw) {
    final m = RegExp(
      r'^([A-Za-z]{3})\s+(\d{1,2})\s+(\d{2}):(\d{2}):(\d{2})\s+(\d{4})(?:\s+GMT)?$',
    ).firstMatch(raw.trim());
    if (m == null) return null;
    const months = {
      'jan': 1,
      'feb': 2,
      'mar': 3,
      'apr': 4,
      'may': 5,
      'jun': 6,
      'jul': 7,
      'aug': 8,
      'sep': 9,
      'oct': 10,
      'nov': 11,
      'dec': 12,
    };
    final month = months[m.group(1)!.toLowerCase()];
    if (month == null) return null;
    return DateTime.utc(
      int.parse(m.group(6)!),
      month,
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
      int.parse(m.group(4)!),
      int.parse(m.group(5)!),
    );
  }

  Widget _buildInspectionDetails(
    V2ColorScheme c,
    DeployServerConfig server,
    ServerInspectionResult? inspection,
    String bundled,
  ) {
    if (_deploy.isInspecting) {
      return V2Card(
        color: c.field,
        borderRadius: V2Radii.row,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: c.textSecondary,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              S.mobDeploySshPolling,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
    }
    if (inspection == null) return const SizedBox.shrink();
    if (!inspection.isSuccess) {
      return V2Card(
        color: c.field,
        borderRadius: V2Radii.row,
        padding: const EdgeInsets.all(12),
        child: Text(
          S.mobDeployConnectFailed(inspection.message),
          style: TextStyle(color: c.textSecondary, fontSize: 13),
        ),
      );
    }

    final status = inspection.serviceStatus;
    final active =
        status == 'systemd_active' ||
        status == 'docker_active' ||
        status == 'process_running';
    final serviceValue = switch (status) {
      'systemd_active' => S.mobDeployServiceSystemd,
      'docker_active' => S.mobDeployServiceDocker,
      'process_running' => S.mobDeployServiceProcess,
      _ => S.mobDeployServiceInactive,
    };
    final installed = comparableServerVersion(inspection.installedVersion);
    final updateAvail =
        installed.isNotEmpty &&
        bundled.isNotEmpty &&
        isNewerServerVersion(installed, bundled);
    final dt = DateTime.fromMillisecondsSinceEpoch(inspection.checkedAtMs);
    String two(int v) => v.toString().padLeft(2, '0');
    final timeStr = inspection.checkedAtMs > 0
        ? '${two(dt.hour)}:${two(dt.minute)}'
        : '—';
    final hasWebPanel = _hasWebPanel(server, inspection);
    final credsSet =
        server.webLogin.trim().isNotEmpty || server.webPass.trim().isNotEmpty;
    final showPanelFooter = hasWebPanel || credsSet;
    final panelValue = !credsSet
        ? S.mobDeployNotSet
        : _panelCredsVisible
        ? [
            server.webLogin.trim(),
            server.webPass.trim(),
          ].where((e) => e.isNotEmpty).join(' · ')
        : '••••••••';

    final cpuLoadVal = double.tryParse(inspection.cpuLoad.trim());
    final cpuRatio = (cpuLoadVal != null && inspection.cpuCores > 0)
        ? (cpuLoadVal / inspection.cpuCores).clamp(0.0, 1.0)
        : null;
    final memRatio = inspection.memTotalMb > 0
        ? (inspection.memUsedMb / inspection.memTotalMb).clamp(0.0, 1.0)
        : null;
    final memPct = memRatio != null ? (memRatio * 100).round() : 0;
    final diskUsedMb = (inspection.diskTotalMb - inspection.diskFreeMb).clamp(
      0,
      inspection.diskTotalMb,
    );
    final diskUsedRatio = inspection.diskTotalMb > 0
        ? (diskUsedMb / inspection.diskTotalMb).clamp(0.0, 1.0)
        : null;
    final diskFreePct = inspection.diskTotalMb > 0
        ? ((inspection.diskFreeMb / inspection.diskTotalMb) * 100)
              .round()
              .clamp(0, 100)
        : 0;
    final diskLow = inspection.diskFreeMb > 0 && inspection.diskFreeMb < 1024;
    final netText = (inspection.netRxBytes > 0 || inspection.netTxBytes > 0)
        ? '↓${_formatBytes(inspection.netRxBytes)} · ↑${_formatBytes(inspection.netTxBytes)}'
        : '';

    final rttColor = inspection.rttMs < 100
        ? c.success
        : (inspection.rttMs < 220 ? c.textSecondary : c.error);

    final tlsParsed = inspection.tlsExpiry.isNotEmpty
        ? _parseOpenSslDate(inspection.tlsExpiry)
        : null;
    String tlsDisplay = inspection.tlsExpiry;
    Color tlsColor = c.textSecondary;
    if (tlsParsed != null) {
      final daysLeft = tlsParsed.difference(DateTime.now().toUtc()).inDays;
      final dateLabel = S.mobDeployFormatTlsDate(tlsParsed.toLocal());
      if (daysLeft < 0) {
        tlsDisplay = '$dateLabel · ${S.mobDeployTlsExpired}';
        tlsColor = c.error;
      } else {
        tlsDisplay = '$dateLabel · ${S.mobDeployDaysLeft(daysLeft)}';
        if (daysLeft < 14) tlsColor = c.textPrimary;
      }
    }

    final tiles = <Widget>[
      if (inspection.cpuLoad.isNotEmpty)
        _metricTile(
          c: c,
          label: 'CPU',
          badge: inspection.cpuCores > 0 ? '${inspection.cpuCores} vCPU' : '',
          value: inspection.cpuLoad,
          progress: cpuRatio,
          progressColor: c.textPrimary,
        ),
      if (inspection.memTotalMb > 0)
        _metricTile(
          c: c,
          label: 'RAM',
          badge: '$memPct%',
          value: '${inspection.memUsedMb} / ${inspection.memTotalMb} MB',
          progress: memRatio,
          progressColor: c.textPrimary,
        ),
      if (inspection.diskTotalMb > 0)
        _metricTile(
          c: c,
          label: S.mobDeployDiskShort,
          badge: '$diskFreePct% ${S.mobDeployDiskFreeShort}',
          badgeColor: diskLow ? c.textPrimary : c.textMuted,
          value:
              '${(inspection.diskFreeMb / 1024).toStringAsFixed(1)} / ${(inspection.diskTotalMb / 1024).toStringAsFixed(1)} GB',
          valueColor: c.textPrimary,
          progress: diskUsedRatio,
          progressColor: c.textPrimary,
        ),
      if (netText.isNotEmpty || inspection.uptimeSec > 0)
        _metricTile(
          c: c,
          label: netText.isNotEmpty
              ? S.mobDeployTrafficLabel
              : S.mobDeployUptimeLabel,
          badge: (netText.isNotEmpty && inspection.uptimeSec > 0)
              ? _formatUptime(inspection.uptimeSec)
              : '',
          value: netText.isNotEmpty
              ? netText
              : _formatUptime(inspection.uptimeSec),
        ),
    ];

    final tileRows = <Widget>[];
    for (var i = 0; i < tiles.length; i += 2) {
      if (i > 0) tileRows.add(const SizedBox(height: 8));
      tileRows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: tiles[i]),
              if (i + 1 < tiles.length) ...[
                const SizedBox(width: 8),
                Expanded(child: tiles[i + 1]),
              ],
            ],
          ),
        ),
      );
    }

    return V2Card(
      color: c.field,
      borderRadius: V2Radii.row,
      borderColor: c.outline,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: active ? c.success : c.error,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  serviceValue,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (inspection.rttMs > 0) ...[
                const SizedBox(width: 8),
                _miniPill(
                  c: c,
                  dotColor: rttColor,
                  text: '${inspection.rttMs} ms',
                  textColor: c.textPrimary,
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _miniPill(
                c: c,
                text: installed.isEmpty
                    ? '${S.mobDeployVersionLabel}: ${S.mobDeployVersionUnknown}'
                    : (updateAvail ? 'v$installed → $bundled' : 'v$installed'),
                textColor: updateAvail ? c.textPrimary : c.textSecondary,
              ),
              if (inspection.arch.isNotEmpty && inspection.arch != 'unknown')
                _miniPill(
                  c: c,
                  text: inspection.arch,
                  textColor: c.textSecondary,
                ),
              if (timeStr != '—')
                _miniPill(
                  c: c,
                  icon: Icons.schedule_rounded,
                  text: timeStr,
                  textColor: c.textMuted,
                ),
            ],
          ),
          if (tileRows.isNotEmpty) ...[const SizedBox(height: 10), ...tileRows],
          if (tlsDisplay.isNotEmpty || showPanelFooter) ...[
            const SizedBox(height: 10),
            Container(height: 1, color: c.outline),
            const SizedBox(height: 9),
          ],
          if (tlsDisplay.isNotEmpty) ...[
            Row(
              children: [
                Icon(
                  Icons.verified_user_outlined,
                  size: 14,
                  color: c.textMuted,
                ),
                const SizedBox(width: 6),
                Text(
                  S.mobDeployTlsPrefix,
                  style: TextStyle(
                    color: c.textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tlsDisplay,
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tlsColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (showPanelFooter) const SizedBox(height: 7),
          ],
          if (showPanelFooter)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: credsSet
                  ? () =>
                        setState(() => _panelCredsVisible = !_panelCredsVisible)
                  : () => unawaited(_openSecrets(server)),
              child: Row(
                children: [
                  Icon(Icons.key_rounded, size: 14, color: c.textMuted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      S.mobDeployPanelLabel,
                      style: TextStyle(
                        color: c.textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Text(
                    panelValue,
                    style: TextStyle(
                      color: _panelCredsVisible
                          ? c.textPrimary
                          : c.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    credsSet
                        ? (_panelCredsVisible
                              ? Icons.visibility_off_rounded
                              : Icons.visibility_rounded)
                        : Icons.chevron_right_rounded,
                    size: 16,
                    color: c.textMuted,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _miniPill({
    required V2ColorScheme c,
    required String text,
    required Color textColor,
    Color? dotColor,
    IconData? icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.outline, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dotColor != null) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
          ] else if (icon != null) ...[
            Icon(icon, size: 12, color: textColor),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              color: textColor,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricTile({
    required V2ColorScheme c,
    required String label,
    required String value,
    String badge = '',
    Color? badgeColor,
    Color? valueColor,
    double? progress,
    Color? progressColor,
  }) {
    return Container(
      constraints: const BoxConstraints(minHeight: 74),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.outline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Text(
                label,
                style: TextStyle(
                  color: c.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (badge.isNotEmpty) ...[
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    badge,
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: badgeColor ?? c.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                color: valueColor ?? c.textPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (progress != null) ...[
            const SizedBox(height: 7),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: progress.clamp(0.0, 1.0),
                minHeight: 3,
                backgroundColor: c.outline,
                valueColor: AlwaysStoppedAnimation<Color>(
                  progressColor ?? c.textPrimary,
                ),
              ),
            ),
          ] else
            const SizedBox(height: 10),
        ],
      ),
    );
  }

  Widget _buildManagementSection(
    V2ColorScheme c,
    DeployServerConfig server,
    bool busy,
  ) {
    final effPeer = server.manualPorts
        ? server.peerPort
        : DeployDefaults.defaultPeerPort;
    final effWeb = server.manualPorts
        ? server.webPort
        : DeployDefaults.defaultWebPort;
    final srvTitle = server.name.trim().isNotEmpty
        ? server.name.trim()
        : server.host.trim();
    final hasWebPanel = _hasWebPanel(
      server,
      _deploy.liveInspectionFor(server.id) ?? server.lastInspection,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (server.deployed) ...[
          V2SettingRow(
            title: S.mobDeployConnectAction,
            subtitle: S.mobDeployConnectSub,
            enabled: !busy,
            trailing: const V2Chevron(),
            onTap: () async {
              final err = await _deploy.connectToServer(server);
              if (!mounted) return;
              if (err != null && err.isNotEmpty) {
                showMobileToast(context, err, isError: true);
              } else {
                showMobileToast(context, S.mobDeployConnectedSwitched);
                widget.onGoToConnection?.call();
              }
            },
          ),
          const SizedBox(height: V2Spacing.xs),
          V2SettingRow(
            title: S.mobDeployShareLinkTitle,
            subtitle: S.mobDeployShareLinkSub,
            enabled: !busy,
            trailing: const V2Chevron(),
            onTap: () => unawaited(
              showMobileShareLinkDialog(
                context,
                serverName: srvTitle,
                onBuildLink: (power, encrypted) => _deploy.buildShareLink(
                  server,
                  power: power,
                  encrypted: encrypted,
                ),
              ),
            ),
          ),
          const SizedBox(height: V2Spacing.xs),
        ],
        V2SettingRow(
          title: S.mobDeployLogsTitle,
          subtitle: S.mobDeployLogsSub,
          enabled: !busy,
          trailing: const V2Chevron(),
          onTap: () async {
            if (!await _ensureSavedAndValid(server) || !mounted) return;
            await showMobileServerLogsDialog(
              context,
              host: server.host,
              onFetch: (src) => _deploy.fetchServiceLogs(server, source: src),
            );
          },
        ),
        const SizedBox(height: V2Spacing.xs),
        V2SettingRow(
          title: S.mobDeployPortsCheckTitle,
          subtitle: S.mobDeployPortsCheckSub,
          enabled: !busy,
          trailing: const V2Chevron(),
          onTap: () async {
            if (!await _ensureSavedAndValid(server) || !mounted) return;
            await showMobileServerPortsDialog(
              context,
              host: server.host,
              onProbe: () => _deploy.checkPorts(server),
            );
          },
        ),
        const SizedBox(height: V2Spacing.xs),
        V2SettingRow(
          title: S.mobDeployPortsRuntimeTitle,
          subtitle: S.mobDeployPortsRuntimeSub(
            effPeer,
            effWeb,
            server.dockerInstall,
          ),
          enabled: !busy,
          trailing: const V2Chevron(),
          onTap: () async {
            final res = await showMobilePortRuntimeDialog(
              context,
              host: server.host,
              initialManualPorts: server.manualPorts,
              initialPeerPort: effPeer,
              initialWebPort: effWeb,
              initialDockerInstall: server.dockerInstall,
              initialWebPanelEnabled: server.webPanelEnabled,
              onOpenDockerInfo: () => showMobileDockerInfoDialog(context),
            );
            if (res == null || !mounted) return;
            server
              ..manualPorts = res.manualPorts
              ..peerPort = res.peerPort
              ..webPort = res.webPort
              ..dockerInstall = res.dockerInstall
              ..webPanelEnabled = res.webPanelEnabled;
            await _deploy.saveServer(server);
            if (mounted) showMobileToast(context, S.mobDeploySavedToast);
          },
        ),
        const SizedBox(height: V2Spacing.xs),
        V2SettingRow(
          title: S.mobDeploySecretsMenuTitle,
          subtitle: S.mobDeploySecretsMenuSub,
          enabled: !busy,
          trailing: const V2Chevron(),
          onTap: () => unawaited(_openSecrets(server)),
        ),
        const SizedBox(height: V2Spacing.xs),
        if (server.deployed) ...[
          if (hasWebPanel) ...[
            V2SettingRow(
              title: S.mobDeployRenewTlsTitle,
              subtitle: S.mobDeployRenewTlsSub,
              enabled: !busy,
              trailing: const V2Chevron(),
              onTap: () async {
                if (!await _ensureSavedAndValid(server) || !mounted) return;
                setState(() => _opBusy = true);
                try {
                  final res = await _deploy.renewTlsCert(server);
                  if (mounted && res.message.isNotEmpty) {
                    showMobileToast(
                      context,
                      res.message,
                      isError: !res.success,
                    );
                  }
                } finally {
                  if (mounted) setState(() => _opBusy = false);
                }
              },
            ),
            const SizedBox(height: V2Spacing.xs),
            V2SettingRow(
              title: S.mobDeployMenuChangePath,
              subtitle: _deploy.isChangingSecretPath
                  ? S.mobDeployBtnChangingPath
                  : S.mobDeployMenuChangePathSub,
              enabled: !busy,
              trailing: _deploy.isChangingSecretPath
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: c.textPrimary,
                      ),
                    )
                  : const V2Chevron(),
              onTap: () async {
                if (!await _ensureSavedAndValid(server) || !mounted) return;
                final ok = await showMobileDeployConfirmDialog(
                  context,
                  title: S.mobDeployChangePathConfirmTitle,
                  subtitle: S.mobDeployChangePathConfirmSub,
                  body: S.mobDeployChangePathConfirmBody,
                  confirmLabel: S.mobDeployChangeAction,
                  icon: Icons.refresh_rounded,
                );
                if (ok && mounted) {
                  final res = await _deploy.changeSecretPath(server);
                  if (mounted && res.message.isNotEmpty) {
                    showMobileToast(
                      context,
                      res.message,
                      isError: !res.success,
                    );
                  }
                }
              },
            ),
            const SizedBox(height: V2Spacing.xs),
          ],
          V2SettingRow(
            title: S.mobDeployMenuReinstall,
            subtitle: S.mobDeployMenuReinstallSub,
            enabled: !busy,
            trailing: const V2Chevron(),
            onTap: () =>
                unawaited(_startDeployFlow(server, DeployActionMode.reinstall)),
          ),
          const SizedBox(height: V2Spacing.xs),
          V2SettingRow(
            title: S.mobDeployBackupExportTitle,
            subtitle: S.mobDeployBackupExportSub,
            enabled: !busy,
            trailing: const V2Chevron(),
            onTap: () async {
              if (!await _ensureSavedAndValid(server) || !mounted) return;
              setState(() => _opBusy = true);
              try {
                final res = await _deploy.exportBackup(server);
                if (!mounted || res.cancelled) return;
                showMobileToast(
                  context,
                  res.success
                      ? S.mobDeployBackupSaved
                      : S.mobDeployBackupFailed,
                  isError: !res.success,
                );
              } finally {
                if (mounted) setState(() => _opBusy = false);
              }
            },
          ),
          const SizedBox(height: V2Spacing.xs),
          V2SettingRow(
            title: S.mobDeployBackupRestoreTitle,
            subtitle: S.mobDeployBackupRestoreSub,
            enabled: !busy,
            trailing: const V2Chevron(),
            onTap: () async {
              if (!await _ensureSavedAndValid(server) || !mounted) return;
              final ok = await showMobileDeployConfirmDialog(
                context,
                title: S.mobDeployBackupRestoreTitle,
                subtitle: server.host,
                body: S.mobDeployBackupRestoreConfirm,
                confirmLabel: S.mobDeployBackupRestoreTitle,
                icon: Icons.restore_rounded,
              );
              if (!ok || !mounted) return;
              setState(() => _opBusy = true);
              try {
                final res = await _deploy.pickAndRestoreBackup(server);
                if (!mounted || res.cancelled) return;
                if (res.message.isNotEmpty) {
                  showMobileToast(context, res.message, isError: !res.success);
                }
              } finally {
                if (mounted) setState(() => _opBusy = false);
              }
            },
          ),
          const SizedBox(height: V2Spacing.xs),
        ],
        V2SettingRow(
          title: S.mobDeployResetHostKeyTitle,
          subtitle: S.mobDeployResetHostKeySub,
          enabled: !busy,
          trailing: const V2Chevron(),
          onTap: () async {
            await _deploy.clearHostKey(server);
            if (mounted) showMobileToast(context, S.mobDeployResetHostKeyToast);
          },
        ),
        const SizedBox(height: V2Spacing.xs),
        V2SettingRow(
          title: S.mobDeployMenuUninstall,
          subtitle: S.mobDeployMenuUninstallSub,
          enabled: !busy,
          trailing: V2Chevron(color: c.error),
          onTap: () => unawaited(_startUninstallFlow(server)),
        ),
        const SizedBox(height: V2Spacing.xs),
        V2SettingRow(
          title: S.mobDeployDeleteAppTitle,
          subtitle: S.mobDeployDeleteAppSub,
          enabled: !busy,
          trailing: Icon(
            Icons.delete_outline_rounded,
            color: c.error,
            size: 20,
          ),
          onTap: () => unawaited(_confirmDeleteFromApp(server)),
        ),
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.label,
    required this.active,
    this.dotColor,
    this.icon,
    this.onTap,
    this.onLongPress,
  });

  final String label;
  final bool active;
  final Color? dotColor;
  final IconData? icon;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: c.field,
          borderRadius: BorderRadius.circular(V2Radii.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null) ...[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
            ] else if (icon != null) ...[
              Icon(icon, size: 14, color: active ? c.textPrimary : c.textMuted),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontFamily: V2Fonts.display,
                color: active ? c.textPrimary : c.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DeployProgressCard extends StatelessWidget {
  const DeployProgressCard({super.key, required this.deploy});

  final DeployService deploy;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final pct = (deploy.deployProgress.clamp(0.0, 1.0) * 100).round();
    return V2Card(
      color: c.bottomSurface,
      borderRadius: V2Radii.hero,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: c.surfaceElevated,
                  borderRadius: BorderRadius.circular(V2Radii.pill),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.build_rounded,
                  size: 19,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  deploy.currentStep.isNotEmpty
                      ? deploy.currentStep
                      : S.mobDeployBtnDeploying,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: V2Fonts.display,
                    color: c.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$pct%',
                style: TextStyle(
                  fontFamily: V2Fonts.display,
                  color: c.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(V2Radii.pill),
            child: LinearProgressIndicator(
              value: deploy.deployProgress.clamp(0.0, 1.0),
              minHeight: 6,
              color: c.contrast,
              backgroundColor: c.outline.withValues(alpha: 0.35),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  S.mobDeployBgNote,
                  style: TextStyle(color: c.textMuted, fontSize: 11),
                ),
              ),
              const SizedBox(width: 8),
              V2PillButton(
                text: S.cancelButton,
                style: V2PillStyle.outline,
                height: 36,
                horizontalPadding: 12,
                fontSize: 12,
                onPressed: () => unawaited(deploy.cancelDeploy()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class DeployResultCard extends StatelessWidget {
  const DeployResultCard({
    super.key,
    required this.result,
    required this.onDismiss,
  });

  final String result;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final success = result == 'success';
    final cancelled = !success && S.isDeployCancelledResult(result);
    final tint = success
        ? c.success
        : cancelled
        ? c.textSecondary
        : c.error;
    return V2Card(
      color: tint.withValues(alpha: 0.12),
      borderRadius: V2Radii.hero,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            success ? Icons.check_rounded : Icons.close_rounded,
            size: 20,
            color: tint,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  success
                      ? S.mobDeployDoneTitle
                      : cancelled
                      ? S.mobDeployCancelledTitle
                      : S.mobDeployErrorTitle,
                  style: TextStyle(
                    fontFamily: V2Fonts.display,
                    color: (success || cancelled) ? c.textPrimary : c.error,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  success ? S.mobDeployDoneBody : result,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: c.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          V2CircleIconButton(icon: Icons.close_rounded, onPressed: onDismiss),
        ],
      ),
    );
  }
}
