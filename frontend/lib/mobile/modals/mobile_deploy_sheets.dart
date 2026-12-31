// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_locale.dart';
import '../../service/deploy_planner.dart';
import '../../service/deploy_service.dart';
import '../widgets/v2_buttons.dart';
import '../widgets/v2_card.dart';
import '../widgets/v2_power_slider.dart';
import '../widgets/v2_setting_row.dart';
import '../widgets/v2_text_field.dart';
import '../widgets/v2_tokens.dart';
import 'v2_dialog_container.dart';

class ServerConfigResult {
  const ServerConfigResult({
    required this.name,
    required this.host,
    required this.sshLogin,
    required this.sshPassword,
    required this.sshPort,
    required this.sshKeysMode,
    this.deleteRequested = false,
  });

  final String name;
  final String host;
  final String sshLogin;
  final String sshPassword;
  final int sshPort;
  final bool sshKeysMode;
  final bool deleteRequested;
}

class DeployOptionsResult {
  const DeployOptionsResult({
    required this.manualPorts,
    required this.peerPort,
    required this.webPort,
    required this.dockerInstall,
    required this.webPanelEnabled,
  });

  final bool manualPorts;
  final int peerPort;
  final int webPort;
  final bool dockerInstall;
  final bool webPanelEnabled;
}

class DeploySecretsResult {
  const DeploySecretsResult({
    required this.mainPass,
    required this.webLogin,
    required this.webPass,
  });

  final String mainPass;
  final String webLogin;
  final String webPass;
}

class SshKeysResult {
  const SshKeysResult({
    required this.privateKey,
    required this.passphrase,
    required this.certificate,
  });

  final String privateKey;
  final String passphrase;
  final String certificate;
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: V2Fonts.display,
          color: c.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Переключатель для использования внутри нижних шторок (`c.field` поверх `c.bottomSurface`).
class _SheetSwitchCard extends StatelessWidget {
  const _SheetSwitchCard({
    required this.title,
    required this.checked,
    required this.onChanged,
    this.enabled = true,
    this.onInfoClick,
  });

  final String title;
  final bool checked;
  final ValueChanged<bool> onChanged;
  final bool enabled;
  final VoidCallback? onInfoClick;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return V2Card(
      color: c.field,
      borderRadius: V2Radii.row,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      onTap: enabled ? () => onChanged(!checked) : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: enabled ? c.textPrimary : c.textMuted,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 10),
            if (onInfoClick != null) ...[
              V2InfoHelpButton(onTap: onInfoClick!),
              const SizedBox(width: 6),
            ],
            V2Switch(checked: checked, onChanged: onChanged, enabled: enabled),
          ],
        ),
      ),
    );
  }
}

class _SheetNoteCard extends StatelessWidget {
  const _SheetNoteCard({
    required this.icon,
    required this.tint,
    required this.text,
    this.useTintForText = false,
  });

  final IconData icon;
  final Color tint;
  final String text;
  final bool useTintForText;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return V2Card(
      color: c.field,
      borderRadius: V2Radii.row,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 16, color: tint),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: useTintForText ? tint : c.textSecondary,
                fontSize: 12,
                height: 1.4,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<ServerConfigResult?> showMobileServerConfigSheet(
  BuildContext context, {
  required DeployServerConfig server,
  required bool connectionOnly,
  required bool isDeploying,
  required FutureOr<void> Function() onOpenSshKeys,
  required FutureOr<void> Function() onOpenSecrets,
  required bool Function() hasSshKeys,
}) {
  return showV2Dialog<ServerConfigResult>(
    context: context,
    builder: (_) => _MobileServerConfigSheet(
      server: server,
      connectionOnly: connectionOnly,
      isDeploying: isDeploying,
      onOpenSshKeys: onOpenSshKeys,
      onOpenSecrets: onOpenSecrets,
      hasSshKeys: hasSshKeys,
    ),
  );
}

class _MobileServerConfigSheet extends StatefulWidget {
  const _MobileServerConfigSheet({
    required this.server,
    required this.connectionOnly,
    required this.isDeploying,
    required this.onOpenSshKeys,
    required this.onOpenSecrets,
    required this.hasSshKeys,
  });

  final DeployServerConfig server;
  final bool connectionOnly;
  final bool isDeploying;
  final FutureOr<void> Function() onOpenSshKeys;
  final FutureOr<void> Function() onOpenSecrets;
  final bool Function() hasSshKeys;

  @override
  State<_MobileServerConfigSheet> createState() =>
      _MobileServerConfigSheetState();
}

class _MobileServerConfigSheetState extends State<_MobileServerConfigSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _loginCtrl;
  late final TextEditingController _passCtrl;
  late final TextEditingController _sshPortCtrl;
  late bool _sshKeysMode;
  bool _passVisible = false;
  bool _showErrors = false;

  @override
  void initState() {
    super.initState();
    final s = widget.server;
    _nameCtrl = TextEditingController(text: s.name);
    _hostCtrl = TextEditingController(text: s.host);
    _loginCtrl = TextEditingController(text: s.sshLogin);
    _passCtrl = TextEditingController(text: s.sshPassword);
    _sshPortCtrl = TextEditingController(
      text: s.host.isEmpty ? '' : s.sshPort.toString(),
    );
    _sshKeysMode = s.sshKeysMode;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _hostCtrl.dispose();
    _loginCtrl.dispose();
    _passCtrl.dispose();
    _sshPortCtrl.dispose();
    super.dispose();
  }

  ServerConfigResult _buildResult({
    required String host,
    required String login,
    required String pass,
    required String portText,
    bool deleteRequested = false,
  }) {
    return ServerConfigResult(
      name: _nameCtrl.text.trim(),
      host: host,
      sshLogin: login,
      sshPassword: pass,
      sshPort: int.tryParse(portText) ?? DeployDefaults.defaultSshPort,
      sshKeysMode: _sshKeysMode,
      deleteRequested: deleteRequested,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final host = _hostCtrl.text.trim();
    final login = _loginCtrl.text.trim();
    final pass = sanitizeSshPassword(_passCtrl.text);
    final portText = _sshPortCtrl.text.trim();
    final hasKey = widget.hasSshKeys();

    final hostInvalid = host.isEmpty;
    final loginInvalid = login.isEmpty;
    final passInvalid = !_sshKeysMode && pass.isEmpty;
    final keysInvalid = _sshKeysMode && !hasKey;
    final portInvalid = portText.isNotEmpty && !isValidDeployPort(portText);
    final canSave =
        !widget.isDeploying &&
        !hostInvalid &&
        !loginInvalid &&
        !passInvalid &&
        !keysInvalid &&
        !portInvalid;

    final isExisting = widget.server.host.trim().isNotEmpty;
    final title = !isExisting && host.isEmpty
        ? S.mobDeployAddServer
        : (widget.connectionOnly
              ? S.mobDeploySshConfigConnection
              : S.mobDeployMenuParams);

    void submit() {
      setState(() => _showErrors = true);
      if (!canSave) return;
      Navigator.of(context).pop(
        _buildResult(host: host, login: login, pass: pass, portText: portText),
      );
    }

    return V2DialogContainer(
      title: title,
      subtitle: isExisting ? widget.server.host.trim() : null,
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
                  icon: Icons.check_rounded,
                  style: V2PillStyle.contrast,
                  height: 50,
                  enabled: !widget.isDeploying,
                  onPressed: submit,
                ),
              ),
            ],
          ),
          if (isExisting && !widget.connectionOnly) ...[
            const SizedBox(height: V2Spacing.xs),
            V2PillButton(
              text: S.delete,
              icon: Icons.delete_rounded,
              style: V2PillStyle.danger,
              height: 50,
              enabled: !widget.isDeploying,
              onPressed: () => Navigator.of(context).pop(
                _buildResult(
                  host: host,
                  login: login,
                  pass: pass,
                  portText: portText,
                  deleteRequested: true,
                ),
              ),
            ),
          ],
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          V2TextField(
            controller: _nameCtrl,
            hint: S.mobDeployServerNameHint,
            enabled: !widget.isDeploying,
          ),
          const SizedBox(height: V2Spacing.md),
          Row(
            children: [
              Expanded(
                child: V2TextField(
                  controller: _hostCtrl,
                  hint: S.mobDeployHostHint,
                  enabled: !widget.isDeploying,
                  isError: _showErrors && hostInvalid,
                  keyboardType: TextInputType.url,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: V2Spacing.sm),
              Expanded(
                child: V2TextField(
                  controller: _loginCtrl,
                  hint: S.mobDeployLoginHint,
                  enabled: !widget.isDeploying,
                  isError: _showErrors && loginInvalid,
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: V2Spacing.md),
          Row(
            children: [
              Expanded(
                child: _sshKeysMode
                    ? V2PillButton(
                        text: hasKey
                            ? S.mobDeploySshKeySet
                            : S.mobDeploySshKeyPick,
                        icon: Icons.key_rounded,
                        style: hasKey
                            ? V2PillStyle.outline
                            : V2PillStyle.contrast,
                        height: 54,
                        enabled: !widget.isDeploying,
                        onPressed: () async {
                          await widget.onOpenSshKeys();
                          if (mounted) setState(() {});
                        },
                      )
                    : V2TextField(
                        controller: _passCtrl,
                        hint: S.mobDeploySshPassHint,
                        enabled: !widget.isDeploying,
                        isError: _showErrors && passInvalid,
                        obscureText: !_passVisible,
                        onChanged: (_) => setState(() {}),
                        trailing: IconButton(
                          onPressed: () =>
                              setState(() => _passVisible = !_passVisible),
                          icon: Icon(
                            _passVisible
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 20,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
              ),
              if (!widget.connectionOnly) ...[
                const SizedBox(width: V2Spacing.sm),
                Expanded(
                  child: V2PillButton(
                    text: S.mobDeployAuthBtn,
                    icon: Icons.lock_rounded,
                    style: V2PillStyle.outline,
                    height: 54,
                    enabled: !widget.isDeploying,
                    onPressed: () async {
                      await widget.onOpenSecrets();
                      if (mounted) setState(() {});
                    },
                  ),
                ),
              ],
            ],
          ),
          if (_showErrors && keysInvalid) ...[
            const SizedBox(height: V2Spacing.xs),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                S.mobDeploySshKeyRequired,
                style: TextStyle(
                  color: c.error,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: V2Spacing.md),
          _SheetSwitchCard(
            title: S.mobDeploySshKeysMode,
            checked: _sshKeysMode,
            enabled: !widget.isDeploying,
            onChanged: (v) => setState(() => _sshKeysMode = v),
          ),
          const SizedBox(height: V2Spacing.md),
          V2TextField(
            controller: _sshPortCtrl,
            hint: S.mobDeploySshPortHint(DeployDefaults.defaultSshPort),
            enabled: !widget.isDeploying,
            isError: _showErrors && portInvalid,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(5),
            ],
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
    );
  }
}

Future<DeployOptionsResult?> showMobileDeployOptionsSheet(
  BuildContext context, {
  required DeployActionMode mode,
  required String host,
  required int sshPort,
  required int initialPeerPort,
  required int initialWebPort,
  required bool initialManualPorts,
  required bool initialDockerInstall,
  bool initialWebPanelEnabled = true,
  required bool Function() isMainPassReady,
  required bool Function() isWebCredsReady,
  required Future<void> Function(bool webPanelEnabled) onOpenSecrets,
  required VoidCallback onOpenDockerInfo,
}) {
  return showV2Dialog<DeployOptionsResult>(
    context: context,
    builder: (_) => _MobileDeployOptionsSheet(
      mode: mode,
      host: host,
      sshPort: sshPort,
      initialPeerPort: initialPeerPort,
      initialWebPort: initialWebPort,
      initialManualPorts: initialManualPorts,
      initialDockerInstall: initialDockerInstall,
      initialWebPanelEnabled: initialWebPanelEnabled,
      isMainPassReady: isMainPassReady,
      isWebCredsReady: isWebCredsReady,
      onOpenSecrets: onOpenSecrets,
      onOpenDockerInfo: onOpenDockerInfo,
    ),
  );
}

class _MobileDeployOptionsSheet extends StatefulWidget {
  const _MobileDeployOptionsSheet({
    required this.mode,
    required this.host,
    required this.sshPort,
    required this.initialPeerPort,
    required this.initialWebPort,
    required this.initialManualPorts,
    required this.initialDockerInstall,
    required this.initialWebPanelEnabled,
    required this.isMainPassReady,
    required this.isWebCredsReady,
    required this.onOpenSecrets,
    required this.onOpenDockerInfo,
  });

  final DeployActionMode mode;
  final String host;
  final int sshPort;
  final int initialPeerPort;
  final int initialWebPort;
  final bool initialManualPorts;
  final bool initialDockerInstall;
  final bool initialWebPanelEnabled;
  final bool Function() isMainPassReady;
  final bool Function() isWebCredsReady;
  final Future<void> Function(bool webPanelEnabled) onOpenSecrets;
  final VoidCallback onOpenDockerInfo;

  @override
  State<_MobileDeployOptionsSheet> createState() =>
      _MobileDeployOptionsSheetState();
}

class _MobileDeployOptionsSheetState extends State<_MobileDeployOptionsSheet> {
  late bool _manualPorts;
  late bool _dockerInstall;
  late bool _webPanelEnabled;
  late final TextEditingController _peerCtrl;
  late final TextEditingController _webCtrl;

  @override
  void initState() {
    super.initState();
    _manualPorts = widget.initialManualPorts;
    _dockerInstall = widget.initialDockerInstall;
    _webPanelEnabled = widget.initialWebPanelEnabled;
    _peerCtrl = TextEditingController(text: widget.initialPeerPort.toString());
    _webCtrl = TextEditingController(text: widget.initialWebPort.toString());
  }

  @override
  void dispose() {
    _peerCtrl.dispose();
    _webCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final mainOk = widget.isMainPassReady();
    final webOk = widget.isWebCredsReady();
    final authReady = mainOk && (!_webPanelEnabled || webOk);
    final portsValid =
        !_manualPorts ||
        (isValidDeployPort(_peerCtrl.text) &&
            (!_webPanelEnabled || isValidDeployPort(_webCtrl.text)));
    final canConfirm = portsValid && authReady;

    return V2DialogContainer(
      title: widget.mode == DeployActionMode.reinstall
          ? S.mobDeployOptReinstallTitle
          : S.mobDeployOptInstallTitle,
      subtitle: '${widget.host} · SSH ${widget.sshPort}',
      icon: Icons.memory_rounded,
      actions: Row(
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
              text: widget.mode == DeployActionMode.reinstall
                  ? S.mobDeployMenuReinstall
                  : S.mobDeployBtnInstall,
              icon: Icons.check_rounded,
              style: V2PillStyle.contrast,
              enabled: canConfirm,
              height: 50,
              onPressed: () {
                final peer =
                    int.tryParse(_peerCtrl.text.trim()) ??
                    DeployDefaults.defaultPeerPort;
                final web =
                    int.tryParse(_webCtrl.text.trim()) ??
                    DeployDefaults.defaultWebPort;
                Navigator.of(context).pop(
                  DeployOptionsResult(
                    manualPorts: _manualPorts,
                    peerPort: _manualPorts ? peer : widget.initialPeerPort,
                    webPort: _manualPorts ? web : widget.initialWebPort,
                    dockerInstall: _dockerInstall,
                    webPanelEnabled: _webPanelEnabled,
                  ),
                );
              },
            ),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SheetSwitchCard(
            title: _webPanelEnabled
                ? S.mobDeployManualPorts
                : S.mobDeployManualPeerPort,
            checked: _manualPorts,
            onChanged: (v) {
              setState(() {
                _manualPorts = v;
                if (!v) {
                  _peerCtrl.text = DeployDefaults.defaultPeerPort.toString();
                  _webCtrl.text = DeployDefaults.defaultWebPort.toString();
                }
              });
            },
          ),
          if (_manualPorts) ...[
            const SizedBox(height: V2Spacing.sm),
            Row(
              children: [
                Expanded(
                  child: V2TextField(
                    controller: _peerCtrl,
                    hint: 'Peer ${DeployDefaults.defaultPeerPort}',
                    isError: !isValidDeployPort(_peerCtrl.text),
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(5),
                    ],
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                if (_webPanelEnabled) ...[
                  const SizedBox(width: V2Spacing.sm),
                  Expanded(
                    child: V2TextField(
                      controller: _webCtrl,
                      hint: 'Web ${DeployDefaults.defaultWebPort}',
                      isError: !isValidDeployPort(_webCtrl.text),
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(5),
                      ],
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: V2Spacing.md),
          _SheetSwitchCard(
            title: S.mobDeployDockerInstall,
            checked: _dockerInstall,
            onInfoClick: widget.onOpenDockerInfo,
            onChanged: (v) => setState(() => _dockerInstall = v),
          ),
          const SizedBox(height: V2Spacing.sm),
          _SheetSwitchCard(
            title: S.mobDeployWebPanelSwitch,
            checked: _webPanelEnabled,
            onChanged: (v) => setState(() => _webPanelEnabled = v),
          ),
          if (!_webPanelEnabled) ...[
            const SizedBox(height: V2Spacing.sm),
            _SheetNoteCard(
              icon: Icons.info_outline_rounded,
              tint: c.textSecondary,
              text: S.mobDeployWebPanelDisabledNote,
            ),
          ],
          const SizedBox(height: V2Spacing.md),
          V2Card(
            color: c.field,
            borderRadius: V2Radii.row,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: authReady ? c.success : c.warning,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.lock_rounded,
                      size: 17,
                      color: authReady ? c.success : c.warning,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        authReady
                            ? S.mobDeployAuthReady
                            : S.mobDeployAuthNeeded,
                        style: TextStyle(
                          fontFamily: V2Fonts.display,
                          color: c.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: V2Spacing.sm),
                    V2PillButton(
                      text: authReady
                          ? S.mobDeployEditBtn
                          : S.mobDeploySetupBtn,
                      style: authReady
                          ? V2PillStyle.outline
                          : V2PillStyle.contrast,
                      height: 38,
                      horizontalPadding: 14,
                      fontSize: 13,
                      onPressed: () async {
                        await widget.onOpenSecrets(_webPanelEnabled);
                        if (mounted) setState(() {});
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _webPanelEnabled
                      ? S.mobDeployAuthSummary(mainOk, webOk)
                      : S.mobDeployTunnelOnlySummary(mainOk),
                  style: TextStyle(
                    color: authReady ? c.textSecondary : c.error,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (widget.mode == DeployActionMode.reinstall) ...[
            const SizedBox(height: V2Spacing.md),
            _SheetNoteCard(
              icon: Icons.warning_amber_rounded,
              tint: c.error,
              text: S.mobDeployReinstallWarn,
              useTintForText: true,
            ),
          ],
        ],
      ),
    );
  }
}

Future<PlanAction?> showMobileDeployPlanSheet(
  BuildContext context, {
  required String host,
  required DeployPlan plan,
  required int? profilePeerPort,
}) {
  return showV2Dialog<PlanAction>(
    context: context,
    builder: (ctx) {
      final c = V2ThemeScope.of(ctx);
      return V2DialogContainer(
        title: S.mobDeployPlanTitle,
        subtitle: host,
        icon: Icons.dns_outlined,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (plan.servers.isEmpty)
              V2Card(
                color: c.field,
                borderRadius: V2Radii.row,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline_rounded,
                      size: 18,
                      color: c.success,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        S.mobDeployPlanClean,
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              _SectionLabel(S.mobDeployPlanFound),
              const SizedBox(height: V2Spacing.xs),
              for (final srv in plan.servers) ...[
                Builder(
                  builder: (_) {
                    final (title, detail) = describeFoundServer(
                      srv,
                      profilePeerPort,
                    );
                    return Padding(
                      padding: const EdgeInsets.only(bottom: V2Spacing.xs),
                      child: V2Card(
                        color: c.field,
                        borderRadius: V2Radii.row,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: c.surfaceElevated,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.dns_rounded,
                                size: 17,
                                color: c.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    style: TextStyle(
                                      fontFamily: V2Fonts.display,
                                      color: c.textPrimary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (detail.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      detail,
                                      style: TextStyle(
                                        color: c.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
            for (final note in plan.notes) ...[
              const SizedBox(height: V2Spacing.xs),
              _SheetNoteCard(
                icon: Icons.info_outline_rounded,
                tint: c.warning,
                text: note,
              ),
            ],
            if (plan.actions.isNotEmpty) ...[
              const SizedBox(height: V2Spacing.md),
              _SectionLabel(S.mobDeployPlanActions),
              const SizedBox(height: V2Spacing.xs),
              for (var i = 0; i < plan.actions.length; i++) ...[
                Builder(
                  builder: (_) {
                    final action = plan.actions[i];
                    final primary = i == 0 && !action.destructive;
                    final bg = primary ? c.surfaceElevated : c.field;
                    final borderColor = primary
                        ? c.outline.withValues(alpha: 0.6)
                        : null;
                    final badgeBg = action.destructive
                        ? V2Colors.dangerAction
                        : primary
                        ? c.field
                        : c.surfaceElevated;
                    final iconData = switch (action.kind) {
                      PlanKind.install => Icons.download_rounded,
                      PlanKind.installNextTo => Icons.add_rounded,
                      PlanKind.update => Icons.cloud_upload_rounded,
                      PlanKind.replace => Icons.replay_rounded,
                    };
                    final tint = action.destructive
                        ? Colors.white
                        : c.textPrimary;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: V2Spacing.sm),
                      child: V2Card(
                        onTap: () => Navigator.of(ctx).pop(action),
                        color: bg,
                        borderColor: borderColor,
                        borderRadius: V2Radii.row,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: badgeBg,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Icon(iconData, size: 18, color: tint),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    action.title,
                                    style: TextStyle(
                                      fontFamily: V2Fonts.display,
                                      color: c.textPrimary,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    action.detail,
                                    style: TextStyle(
                                      color: c.textSecondary,
                                      fontSize: 12,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            const V2Chevron(),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ] else if (plan.notes.isNotEmpty) ...[
              const SizedBox(height: V2Spacing.sm),
              Padding(
                padding: const EdgeInsets.only(left: 2),
                child: Text(
                  S.mobDeployPlanEmpty,
                  style: TextStyle(color: c.textMuted, fontSize: 12),
                ),
              ),
            ],
          ],
        ),
      );
    },
  );
}

Future<FoundServer?> showMobileServerRemovalSheet(
  BuildContext context, {
  required String host,
  required List<FoundServer> servers,
  required List<String> notes,
}) {
  return showV2Dialog<FoundServer>(
    context: context,
    builder: (ctx) {
      final c = V2ThemeScope.of(ctx);
      return V2DialogContainer(
        title: S.mobDeployRemovalTitle,
        subtitle: host,
        icon: Icons.delete_outline_rounded,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (servers.isEmpty)
              V2Card(
                color: c.field,
                borderRadius: V2Radii.row,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: c.textSecondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        S.mobDeployRemovalNothing,
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              _SectionLabel(S.mobDeployRemovalWhat),
              const SizedBox(height: V2Spacing.xs),
              for (final srv in servers) ...[
                Builder(
                  builder: (_) {
                    final (title, detail) = describeFoundServer(srv, null);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: V2Spacing.sm),
                      child: V2Card(
                        onTap: () => Navigator.of(ctx).pop(srv),
                        color: c.field,
                        borderRadius: V2Radii.row,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: const BoxDecoration(
                                color: V2Colors.dangerAction,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                Icons.delete_rounded,
                                size: 18,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    style: TextStyle(
                                      fontFamily: V2Fonts.display,
                                      color: c.textPrimary,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (detail.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      detail,
                                      style: TextStyle(
                                        color: c.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            const V2Chevron(),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
            for (final note in notes) ...[
              const SizedBox(height: V2Spacing.xs),
              _SheetNoteCard(
                icon: Icons.warning_amber_rounded,
                tint: c.warning,
                text: note,
              ),
            ],
          ],
        ),
      );
    },
  );
}

Future<DeploySecretsResult?> showMobileDeploySecretsDialog(
  BuildContext context, {
  required String initialMainPass,
  required String initialWebLogin,
  required String initialWebPass,
  bool showWebCreds = true,
  Future<({String user, String pass})?>? remoteWebCredsFuture,
}) {
  return showV2Dialog<DeploySecretsResult>(
    context: context,
    builder: (_) => _MobileDeploySecretsDialog(
      initialMainPass: initialMainPass,
      initialWebLogin: initialWebLogin,
      initialWebPass: initialWebPass,
      showWebCreds: showWebCreds,
      remoteWebCredsFuture: remoteWebCredsFuture,
    ),
  );
}

class _MobileDeploySecretsDialog extends StatefulWidget {
  const _MobileDeploySecretsDialog({
    required this.initialMainPass,
    required this.initialWebLogin,
    required this.initialWebPass,
    required this.showWebCreds,
    this.remoteWebCredsFuture,
  });

  final String initialMainPass;
  final String initialWebLogin;
  final String initialWebPass;
  final bool showWebCreds;
  final Future<({String user, String pass})?>? remoteWebCredsFuture;

  @override
  State<_MobileDeploySecretsDialog> createState() =>
      _MobileDeploySecretsDialogState();
}

class _MobileDeploySecretsDialogState
    extends State<_MobileDeploySecretsDialog> {
  late final TextEditingController _mainCtrl;
  late final TextEditingController _webLoginCtrl;
  late final TextEditingController _webPassCtrl;
  bool _mainVisible = false;
  bool _webLoginVisible = false;
  bool _webPassVisible = false;
  bool _webEdited = false;
  bool _prefilledRemote = false;

  @override
  void initState() {
    super.initState();
    _mainCtrl = TextEditingController(
      text: widget.initialMainPass.trim().isNotEmpty
          ? widget.initialMainPass.trim()
          : generate16CharPassword(),
    );
    _webLoginCtrl = TextEditingController(text: widget.initialWebLogin);
    _webPassCtrl = TextEditingController(
      text:
          widget.initialWebPass.trim().isEmpty &&
              widget.remoteWebCredsFuture == null
          ? generatePanelPassword()
          : widget.initialWebPass,
    );
    _loadRemote();
  }

  Future<void> _loadRemote() async {
    final future = widget.remoteWebCredsFuture;
    if (future == null) return;
    final creds = await future;
    if (!mounted || creds == null || _webEdited) return;
    setState(() {
      _webLoginCtrl.text = creds.user;
      _webPassCtrl.text = creds.pass;
      _prefilledRemote = true;
    });
  }

  @override
  void dispose() {
    _mainCtrl.dispose();
    _webLoginCtrl.dispose();
    _webPassCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final mainPass = _mainCtrl.text.replaceAll(RegExp(r'\s+'), '');
    final webLogin = _webLoginCtrl.text.replaceAll(RegExp(r'\s+'), '');
    final webPass = _webPassCtrl.text.replaceAll(RegExp(r'\s+'), '');

    final mainValid = isValidTunnelPassword16(mainPass);
    final loginValid = !widget.showWebCreds || isValidAlphaNumSecret(webLogin);
    final webPassValid = !widget.showWebCreds || isValidAlphaNumSecret(webPass);
    final canSave = mainValid && loginValid && webPassValid;

    return V2DialogContainer(
      title: S.mobDeployAuthBtn,
      subtitle: S.mobDeploySecretsSub,
      icon: Icons.key_rounded,
      actions: Row(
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
              icon: Icons.check_rounded,
              style: V2PillStyle.contrast,
              enabled: canSave,
              height: 50,
              onPressed: () => Navigator.of(context).pop(
                DeploySecretsResult(
                  mainPass: mainPass,
                  webLogin: webLogin,
                  webPass: webPass,
                ),
              ),
            ),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionLabel(S.mobDeployTunnelPassLabel),
          const SizedBox(height: V2Spacing.xs),
          Row(
            children: [
              Expanded(
                child: V2TextField(
                  controller: _mainCtrl,
                  hint: S.mobDeployTunnelPassHint,
                  isError: mainPass.isNotEmpty && !mainValid,
                  obscureText: !_mainVisible,
                  inputFormatters: [LengthLimitingTextInputFormatter(16)],
                  onChanged: (_) => setState(() {}),
                  trailing: IconButton(
                    onPressed: () =>
                        setState(() => _mainVisible = !_mainVisible),
                    icon: Icon(
                      _mainVisible
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 20,
                      color: c.textSecondary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: V2Spacing.sm),
              V2SquareIconButton(
                icon: Icons.refresh_rounded,
                size: 54,
                iconSize: 22,
                backgroundColor: c.field,
                iconColor: c.textPrimary,
                onPressed: () => setState(() {
                  _mainCtrl.text = generate16CharPassword();
                }),
              ),
            ],
          ),
          if (mainPass.isNotEmpty && !mainValid) ...[
            const SizedBox(height: V2Spacing.xxs),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                S.mobDeployErrPass16,
                style: TextStyle(
                  color: c.error,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          if (widget.showWebCreds) ...[
            const SizedBox(height: V2Spacing.md),
            _SectionLabel(S.mobDeployWebCredsLabel),
            if (_prefilledRemote) ...[
              const SizedBox(height: V2Spacing.xxs),
              Padding(
                padding: const EdgeInsets.only(left: 2),
                child: Row(
                  children: [
                    Icon(
                      Icons.cloud_done_outlined,
                      size: 13,
                      color: c.textSecondary,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        S.mobDeployPrefilledFromServer,
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: V2Spacing.xs),
            V2TextField(
              controller: _webLoginCtrl,
              hint: S.mobDeployWebLoginHint,
              isError: webLogin.isNotEmpty && !loginValid,
              obscureText: !_webLoginVisible,
              onChanged: (_) => setState(() => _webEdited = true),
              trailing: IconButton(
                onPressed: () =>
                    setState(() => _webLoginVisible = !_webLoginVisible),
                icon: Icon(
                  _webLoginVisible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 20,
                  color: c.textSecondary,
                ),
              ),
            ),
            if (webLogin.isNotEmpty && !loginValid) ...[
              const SizedBox(height: V2Spacing.xxs),
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(
                  S.mobDeployAllowedAlphaNum,
                  style: TextStyle(
                    color: c.error,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: V2Spacing.sm),
            Row(
              children: [
                Expanded(
                  child: V2TextField(
                    controller: _webPassCtrl,
                    hint: S.mobDeployWebPassHint,
                    isError: webPass.isNotEmpty && !webPassValid,
                    obscureText: !_webPassVisible,
                    onChanged: (_) => setState(() => _webEdited = true),
                    trailing: IconButton(
                      onPressed: () =>
                          setState(() => _webPassVisible = !_webPassVisible),
                      icon: Icon(
                        _webPassVisible
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 20,
                        color: c.textSecondary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: V2Spacing.sm),
                V2SquareIconButton(
                  icon: Icons.refresh_rounded,
                  size: 54,
                  iconSize: 22,
                  backgroundColor: c.field,
                  iconColor: c.textPrimary,
                  onPressed: () => setState(() {
                    _webEdited = true;
                    _webPassCtrl.text = generatePanelPassword();
                  }),
                ),
              ],
            ),
            if (webPass.isNotEmpty && !webPassValid) ...[
              const SizedBox(height: V2Spacing.xxs),
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(
                  S.mobDeployAllowedAlphaNum,
                  style: TextStyle(
                    color: c.error,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

Future<SshKeysResult?> showMobileSshKeysDialog(
  BuildContext context, {
  required String initialPrivateKey,
  required String initialPassphrase,
  required String initialCertificate,
}) {
  return showV2Dialog<SshKeysResult>(
    context: context,
    builder: (_) => _MobileSshKeysDialog(
      initialPrivateKey: initialPrivateKey,
      initialPassphrase: initialPassphrase,
      initialCertificate: initialCertificate,
    ),
  );
}

class _MobileSshKeysDialog extends StatefulWidget {
  const _MobileSshKeysDialog({
    required this.initialPrivateKey,
    required this.initialPassphrase,
    required this.initialCertificate,
  });

  final String initialPrivateKey;
  final String initialPassphrase;
  final String initialCertificate;

  @override
  State<_MobileSshKeysDialog> createState() => _MobileSshKeysDialogState();
}

class _MobileSshKeysDialogState extends State<_MobileSshKeysDialog> {
  late final TextEditingController _keyCtrl;
  late final TextEditingController _passCtrl;
  late final TextEditingController _certCtrl;
  bool _passVisible = false;
  String? _keyErr;
  String? _certErr;

  @override
  void initState() {
    super.initState();
    _keyCtrl = TextEditingController(text: widget.initialPrivateKey);
    _passCtrl = TextEditingController(text: widget.initialPassphrase);
    _certCtrl = TextEditingController(text: widget.initialCertificate);
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
    _passCtrl.dispose();
    _certCtrl.dispose();
    super.dispose();
  }

  void _save() {
    final kErr = validateSshPrivateKey(_keyCtrl.text, _passCtrl.text);
    final cErr = validateSshCertificate(_certCtrl.text);
    if (kErr != null || cErr != null) {
      setState(() {
        _keyErr = kErr;
        _certErr = cErr;
      });
      return;
    }
    Navigator.of(context).pop(
      SshKeysResult(
        privateKey: _keyCtrl.text.trim(),
        passphrase: _passCtrl.text,
        certificate: _certCtrl.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return V2DialogContainer(
      title: S.mobDeploySshKeysTitle,
      icon: Icons.key_rounded,
      actions: Row(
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
              icon: Icons.check_rounded,
              style: V2PillStyle.contrast,
              height: 50,
              onPressed: _save,
            ),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SheetNoteCard(
            icon: Icons.info_outline_rounded,
            tint: c.textSecondary,
            text: S.mobDeploySshKeysDesc,
          ),
          const SizedBox(height: V2Spacing.md),
          _SectionLabel(S.mobDeploySshPrivateKeyLabel),
          const SizedBox(height: V2Spacing.xs),
          V2TextField(
            controller: _keyCtrl,
            hint: '-----BEGIN OPENSSH PRIVATE KEY-----',
            isError: _keyErr != null,
            maxLines: 5,
            onChanged: (_) => setState(() => _keyErr = null),
          ),
          if (_keyErr != null) ...[
            const SizedBox(height: V2Spacing.xxs),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                _keyErr!,
                style: TextStyle(
                  color: c.error,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: V2Spacing.md),
          _SectionLabel(S.mobDeploySshPassphraseLabel),
          const SizedBox(height: V2Spacing.xs),
          V2TextField(
            controller: _passCtrl,
            hint: 'Passphrase',
            obscureText: !_passVisible,
            onChanged: (_) => setState(() => _keyErr = null),
            trailing: IconButton(
              onPressed: () => setState(() => _passVisible = !_passVisible),
              icon: Icon(
                _passVisible
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 20,
                color: c.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: V2Spacing.md),
          _SectionLabel(S.mobDeploySshCertLabel),
          const SizedBox(height: V2Spacing.xs),
          V2TextField(
            controller: _certCtrl,
            hint: 'ssh-ed25519-cert-v01@openssh.com ...',
            isError: _certErr != null,
            maxLines: 3,
            onChanged: (_) => setState(() => _certErr = null),
          ),
          if (_certErr != null) ...[
            const SizedBox(height: V2Spacing.xxs),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                _certErr!,
                style: TextStyle(
                  color: c.error,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

Future<void> showMobileDockerInfoDialog(BuildContext context) {
  return showV2Dialog<void>(
    context: context,
    builder: (ctx) {
      final c = V2ThemeScope.of(ctx);
      return V2DialogContainer(
        title: S.mobDeployDockerTitle,
        icon: Icons.info_outline_rounded,
        actions: V2PillButton(
          text: S.mobGotIt,
          style: V2PillStyle.contrast,
          height: 50,
          onPressed: () => Navigator.of(ctx).pop(),
        ),
        child: V2Card(
          color: c.field,
          borderRadius: V2Radii.dialog,
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                S.mobDeployDockerP1,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: V2Spacing.md),
              Divider(
                height: 1,
                thickness: 0.8,
                color: c.outline.withValues(alpha: 0.5),
              ),
              const SizedBox(height: V2Spacing.md),
              Text(
                S.mobDeployDockerP2,
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<bool> showMobileUninstallConfirmDialog(
  BuildContext context, {
  required String title,
  required String description,
  required String confirmLabel,
}) async {
  final res = await showV2Dialog<bool>(
    context: context,
    builder: (_) => _MobileUninstallConfirmDialog(
      title: title,
      description: description,
      confirmLabel: confirmLabel,
    ),
  );
  return res == true;
}

class _MobileUninstallConfirmDialog extends StatefulWidget {
  const _MobileUninstallConfirmDialog({
    required this.title,
    required this.description,
    required this.confirmLabel,
  });

  final String title;
  final String description;
  final String confirmLabel;

  @override
  State<_MobileUninstallConfirmDialog> createState() =>
      _MobileUninstallConfirmDialogState();
}

class _MobileUninstallConfirmDialogState
    extends State<_MobileUninstallConfirmDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final normalized = _ctrl.text.trim().toLowerCase();
    final confirmed = normalized == 'yes' || normalized == '\u0434\u0430';
    return V2DialogContainer(
      title: widget.title,
      icon: Icons.delete_rounded,
      actions: Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: S.cancelButton,
              style: V2PillStyle.outline,
              height: 50,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ),
          const SizedBox(width: V2Spacing.sm),
          Expanded(
            child: V2PillButton(
              text: widget.confirmLabel,
              style: V2PillStyle.contrast,
              enabled: confirmed,
              height: 50,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SheetNoteCard(
            icon: Icons.warning_amber_rounded,
            tint: c.error,
            text: widget.description,
          ),
          const SizedBox(height: V2Spacing.md),
          Text(
            S.mobDeployUninstallConfirmPrompt,
            style: TextStyle(
              fontFamily: V2Fonts.display,
              color: c.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: V2Spacing.xs),
          V2TextField(
            controller: _ctrl,
            hint: S.mobDeployUninstallHint,
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
    );
  }
}

Future<bool> showMobileDeployConfirmDialog(
  BuildContext context, {
  required String title,
  required String subtitle,
  required String body,
  required String confirmLabel,
  IconData icon = Icons.warning_amber_rounded,
}) async {
  final res = await showV2Dialog<bool>(
    context: context,
    builder: (ctx) {
      final c = V2ThemeScope.of(ctx);
      return V2DialogContainer(
        title: title,
        subtitle: subtitle,
        icon: icon,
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
                text: confirmLabel,
                style: V2PillStyle.contrast,
                height: 50,
                onPressed: () => Navigator.of(ctx).pop(true),
              ),
            ),
          ],
        ),
        child: V2Card(
          color: c.field,
          borderRadius: V2Radii.row,
          padding: const EdgeInsets.all(14),
          child: Text(
            body,
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
        ),
      );
    },
  );
  return res == true;
}

Future<void> showMobileServerLogsDialog(
  BuildContext context, {
  required String host,
  required Future<({bool success, String logs})> Function(String source)
  onFetch,
}) {
  return showV2Dialog<void>(
    context: context,
    builder: (_) => _MobileServerLogsDialog(host: host, onFetch: onFetch),
  );
}

class _MobileServerLogsDialog extends StatefulWidget {
  const _MobileServerLogsDialog({required this.host, required this.onFetch});

  final String host;
  final Future<({bool success, String logs})> Function(String source) onFetch;

  @override
  State<_MobileServerLogsDialog> createState() =>
      _MobileServerLogsDialogState();
}

class _MobileServerLogsDialogState extends State<_MobileServerLogsDialog> {
  String _source = 'service';
  bool _loading = true;
  String _logs = '';
  bool _ok = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final res = await widget.onFetch(_source);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _ok = res.success;
      _logs = res.logs.trim();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return V2DialogContainer(
      title: S.mobDeployLogsTitle,
      subtitle: widget.host,
      icon: Icons.terminal_rounded,
      scrollable: false,
      maxHeightFraction: 0.86,
      actions: Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: S.refreshButton,
              icon: Icons.refresh_rounded,
              style: V2PillStyle.outline,
              height: 48,
              enabled: !_loading,
              onPressed: _load,
            ),
          ),
          const SizedBox(width: V2Spacing.sm),
          Expanded(
            child: V2PillButton(
              text: S.copy,
              icon: Icons.copy_rounded,
              style: V2PillStyle.contrast,
              height: 48,
              enabled: !_loading && _logs.isNotEmpty,
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _logs));
                if (context.mounted) showMobileToast(context, S.copied);
              },
            ),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: V2PillButton(
                  text: S.mobDeployLogsTabService,
                  style: _source == 'service'
                      ? V2PillStyle.contrast
                      : V2PillStyle.outline,
                  height: 38,
                  fontSize: 13,
                  onPressed: () {
                    if (_source == 'service') return;
                    setState(() => _source = 'service');
                    _load();
                  },
                ),
              ),
              const SizedBox(width: V2Spacing.sm),
              Expanded(
                child: V2PillButton(
                  text: S.mobDeployLogsTabInstall,
                  style: _source == 'install'
                      ? V2PillStyle.contrast
                      : V2PillStyle.outline,
                  height: 38,
                  fontSize: 13,
                  onPressed: () {
                    if (_source == 'install') return;
                    setState(() => _source = 'install');
                    _load();
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: V2Spacing.sm),
          Flexible(
            child: Container(
              constraints: const BoxConstraints(minHeight: 220),
              decoration: BoxDecoration(
                color: c.field,
                borderRadius: BorderRadius.circular(V2Radii.row),
              ),
              padding: const EdgeInsets.all(12),
              child: _loading
                  ? Center(
                      child: CircularProgressIndicator(color: c.textSecondary),
                    )
                  : _logs.isEmpty
                  ? Center(
                      child: Text(
                        S.mobDeployLogsEmpty,
                        style: TextStyle(color: c.textMuted, fontSize: 13),
                      ),
                    )
                  : SingleChildScrollView(
                      reverse: true,
                      child: SelectableText(
                        _logs,
                        style: TextStyle(
                          fontFamily: V2Fonts.mono,
                          color: _ok ? c.textPrimary : c.error,
                          fontSize: 11,
                          height: 1.4,
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> showMobileServerPortsDialog(
  BuildContext context, {
  required String host,
  required Future<ServerPortProbeResult> Function() onProbe,
}) {
  return showV2Dialog<void>(
    context: context,
    builder: (_) => _MobileServerPortsDialog(host: host, onProbe: onProbe),
  );
}

class _MobileServerPortsDialog extends StatefulWidget {
  const _MobileServerPortsDialog({required this.host, required this.onProbe});

  final String host;
  final Future<ServerPortProbeResult> Function() onProbe;

  @override
  State<_MobileServerPortsDialog> createState() =>
      _MobileServerPortsDialogState();
}

class _MobileServerPortsDialogState extends State<_MobileServerPortsDialog> {
  bool _loading = true;
  ServerPortProbeResult? _result;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final res = await widget.onProbe();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _result = res;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final r = _result;
    return V2DialogContainer(
      title: S.mobDeployPortsCheckTitle,
      subtitle: widget.host,
      icon: Icons.lan_rounded,
      actions: Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: S.refreshButton,
              icon: Icons.refresh_rounded,
              style: V2PillStyle.outline,
              height: 48,
              enabled: !_loading,
              onPressed: _load,
            ),
          ),
          const SizedBox(width: V2Spacing.sm),
          Expanded(
            child: V2PillButton(
              text: S.mobClose,
              style: V2PillStyle.contrast,
              height: 48,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
      child: _loading
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: CircularProgressIndicator(color: c.textSecondary),
              ),
            )
          : r == null || !r.isSuccess
          ? _SheetNoteCard(
              icon: Icons.error_outline_rounded,
              tint: c.error,
              text: r?.message ?? S.mobDeployConnectFailed('?'),
              useTintForText: true,
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final p in r.ports) ...[
                  V2Card(
                    color: c.field,
                    borderRadius: V2Radii.row,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: p.busy ? c.textSecondary : c.success,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${p.port}${p.protos.isNotEmpty ? ' · ${p.protos.toUpperCase()}' : ''}',
                                style: TextStyle(
                                  fontFamily: V2Fonts.display,
                                  color: c.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                p.busy
                                    ? S.mobDeployPortBusy(p.holder)
                                    : S.mobDeployPortFree,
                                style: TextStyle(
                                  color: p.busy ? c.textSecondary : c.success,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: V2Spacing.sm),
                ],
                if (r.firewall.isNotEmpty)
                  V2Card(
                    color: c.field,
                    borderRadius: V2Radii.row,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            S.mobDeployFirewallLabel,
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        Text(
                          r.firewall,
                          style: TextStyle(
                            fontFamily: V2Fonts.display,
                            color: c.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

Future<void> showMobileShareLinkDialog(
  BuildContext context, {
  required String serverName,
  required Future<String?> Function(int power, bool encrypted) onBuildLink,
}) {
  return showV2Dialog<void>(
    context: context,
    builder: (_) => _MobileShareLinkDialog(
      serverName: serverName,
      onBuildLink: onBuildLink,
    ),
  );
}

class _MobileShareLinkDialog extends StatefulWidget {
  const _MobileShareLinkDialog({
    required this.serverName,
    required this.onBuildLink,
  });

  final String serverName;
  final Future<String?> Function(int power, bool encrypted) onBuildLink;

  @override
  State<_MobileShareLinkDialog> createState() => _MobileShareLinkDialogState();
}

class _MobileShareLinkDialogState extends State<_MobileShareLinkDialog> {
  int _power = 30;
  bool _encrypted = true;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    return V2DialogContainer(
      title: S.mobDeployShareLinkTitle,
      subtitle: widget.serverName,
      icon: Icons.link_rounded,
      actions: Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: S.cancelButton,
              style: V2PillStyle.outline,
              height: 48,
              fontSize: 13,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          const SizedBox(width: V2Spacing.sm),
          Expanded(
            child: V2PillButton(
              text: S.mobDeployCopyLinkAction,
              icon: Icons.copy_rounded,
              style: V2PillStyle.contrast,
              loading: _busy,
              height: 48,
              fontSize: 13,
              onPressed: () async {
                setState(() => _busy = true);
                try {
                  final link = await widget.onBuildLink(_power, _encrypted);
                  if (!context.mounted) return;
                  if (link == null || link.isEmpty) {
                    showMobileToast(
                      context,
                      S.mobDeployConnectNeedPass,
                      isError: true,
                    );
                    return;
                  }
                  await Clipboard.setData(ClipboardData(text: link));
                  if (!context.mounted) return;
                  Navigator.of(context).pop();
                  showMobileToast(context, S.copied);
                } finally {
                  if (mounted) setState(() => _busy = false);
                }
              },
            ),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          V2PowerSlider(
            value: _power,
            onChanged: (v) => setState(() => _power = v),
          ),
          const SizedBox(height: V2Spacing.sm),
          _SheetSwitchCard(
            title: S.mobDeployShareEncrypted,
            checked: _encrypted,
            onChanged: (v) => setState(() => _encrypted = v),
          ),
        ],
      ),
    );
  }
}

Future<DeployOptionsResult?> showMobilePortRuntimeDialog(
  BuildContext context, {
  required String host,
  required bool initialManualPorts,
  required int initialPeerPort,
  required int initialWebPort,
  required bool initialDockerInstall,
  bool initialWebPanelEnabled = true,
  required VoidCallback onOpenDockerInfo,
}) {
  return showV2Dialog<DeployOptionsResult>(
    context: context,
    builder: (_) => _MobilePortRuntimeDialog(
      host: host,
      initialManualPorts: initialManualPorts,
      initialPeerPort: initialPeerPort,
      initialWebPort: initialWebPort,
      initialDockerInstall: initialDockerInstall,
      initialWebPanelEnabled: initialWebPanelEnabled,
      onOpenDockerInfo: onOpenDockerInfo,
    ),
  );
}

class _MobilePortRuntimeDialog extends StatefulWidget {
  const _MobilePortRuntimeDialog({
    required this.host,
    required this.initialManualPorts,
    required this.initialPeerPort,
    required this.initialWebPort,
    required this.initialDockerInstall,
    required this.initialWebPanelEnabled,
    required this.onOpenDockerInfo,
  });

  final String host;
  final bool initialManualPorts;
  final int initialPeerPort;
  final int initialWebPort;
  final bool initialDockerInstall;
  final bool initialWebPanelEnabled;
  final VoidCallback onOpenDockerInfo;

  @override
  State<_MobilePortRuntimeDialog> createState() =>
      _MobilePortRuntimeDialogState();
}

class _MobilePortRuntimeDialogState extends State<_MobilePortRuntimeDialog> {
  late bool _manualPorts;
  late bool _dockerInstall;
  late bool _webPanelEnabled;
  late final TextEditingController _peerCtrl;
  late final TextEditingController _webCtrl;

  @override
  void initState() {
    super.initState();
    _manualPorts = widget.initialManualPorts;
    _dockerInstall = widget.initialDockerInstall;
    _webPanelEnabled = widget.initialWebPanelEnabled;
    _peerCtrl = TextEditingController(text: widget.initialPeerPort.toString());
    _webCtrl = TextEditingController(text: widget.initialWebPort.toString());
  }

  @override
  void dispose() {
    _peerCtrl.dispose();
    _webCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final portsValid =
        !_manualPorts ||
        (isValidDeployPort(_peerCtrl.text) &&
            (!_webPanelEnabled || isValidDeployPort(_webCtrl.text)));
    return V2DialogContainer(
      title: S.mobDeployPortsRuntimeTitle,
      subtitle: widget.host,
      icon: Icons.tune_rounded,
      actions: Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: S.cancelButton,
              style: V2PillStyle.outline,
              height: 48,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          const SizedBox(width: V2Spacing.sm),
          Expanded(
            child: V2PillButton(
              text: S.save,
              icon: Icons.check_rounded,
              style: V2PillStyle.contrast,
              enabled: portsValid,
              height: 48,
              onPressed: () {
                final peer =
                    int.tryParse(_peerCtrl.text.trim()) ??
                    DeployDefaults.defaultPeerPort;
                final web =
                    int.tryParse(_webCtrl.text.trim()) ??
                    DeployDefaults.defaultWebPort;
                Navigator.of(context).pop(
                  DeployOptionsResult(
                    manualPorts: _manualPorts,
                    peerPort: _manualPorts
                        ? peer
                        : DeployDefaults.defaultPeerPort,
                    webPort: _manualPorts ? web : DeployDefaults.defaultWebPort,
                    dockerInstall: _dockerInstall,
                    webPanelEnabled: _webPanelEnabled,
                  ),
                );
              },
            ),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SheetSwitchCard(
            title: _webPanelEnabled
                ? S.mobDeployManualPorts
                : S.mobDeployManualPeerPort,
            checked: _manualPorts,
            onChanged: (v) {
              setState(() {
                _manualPorts = v;
                if (!v) {
                  _peerCtrl.text = DeployDefaults.defaultPeerPort.toString();
                  _webCtrl.text = DeployDefaults.defaultWebPort.toString();
                }
              });
            },
          ),
          if (_manualPorts) ...[
            const SizedBox(height: V2Spacing.sm),
            Row(
              children: [
                Expanded(
                  child: V2TextField(
                    controller: _peerCtrl,
                    hint: 'Peer ${DeployDefaults.defaultPeerPort}',
                    isError: !isValidDeployPort(_peerCtrl.text),
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(5),
                    ],
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                if (_webPanelEnabled) ...[
                  const SizedBox(width: V2Spacing.sm),
                  Expanded(
                    child: V2TextField(
                      controller: _webCtrl,
                      hint: 'Web ${DeployDefaults.defaultWebPort}',
                      isError: !isValidDeployPort(_webCtrl.text),
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(5),
                      ],
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: V2Spacing.sm),
          _SheetSwitchCard(
            title: S.mobDeployDockerInstall,
            checked: _dockerInstall,
            onInfoClick: widget.onOpenDockerInfo,
            onChanged: (v) => setState(() => _dockerInstall = v),
          ),
          const SizedBox(height: V2Spacing.sm),
          _SheetSwitchCard(
            title: S.mobDeployWebPanelSwitch,
            checked: _webPanelEnabled,
            onChanged: (v) => setState(() => _webPanelEnabled = v),
          ),
        ],
      ),
    );
  }
}
