// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n/app_locale.dart';
import '../models/server_profile.dart';
import 'connect.dart';
import 'csqtt_link_crypto.dart';
import 'db.dart';
import 'deploy_planner.dart';
import 'logs.dart';
import 'server_media_cache.dart';

class ServerInspectionResult {
  const ServerInspectionResult({
    this.checkedAtMs = 0,
    this.isSuccess = false,
    this.arch = '',
    this.serviceStatus = '',
    this.installedVersion = '',
    this.message = '',
    this.panelAvailable = false,
    this.panelEnabled = true,
    this.rttMs = 0,
    this.cpuLoad = '',
    this.cpuCores = 0,
    this.memUsedMb = 0,
    this.memTotalMb = 0,
    this.diskUsedMb = 0,
    this.diskFreeMb = 0,
    this.diskTotalMb = 0,
    this.uptimeSec = 0,
    this.netRxBytes = 0,
    this.netTxBytes = 0,
    this.tlsExpiry = '',
    this.remoteSecretPath = '',
    this.remoteWebUser = '',
    this.remoteWebPass = '',
    this.remoteMainPass = '',
    this.remotePeerPort = 0,
    this.remoteWebPort = 0,
    this.remoteDocker = false,
  });

  final int checkedAtMs;
  final bool isSuccess;
  final String arch;
  final String serviceStatus;
  final String installedVersion;
  final String message;
  final bool panelAvailable;
  final bool panelEnabled;
  final int rttMs;
  final String cpuLoad;
  final int cpuCores;
  final int memUsedMb;
  final int memTotalMb;
  final int diskUsedMb;
  final int diskFreeMb;
  final int diskTotalMb;
  final int uptimeSec;
  final int netRxBytes;
  final int netTxBytes;
  final String tlsExpiry;
  final String remoteSecretPath;
  final String remoteWebUser;
  final String remoteWebPass;
  final String remoteMainPass;
  final int remotePeerPort;
  final int remoteWebPort;
  final bool remoteDocker;

  bool get confirmsDeployment {
    if (!isSuccess) return false;
    if (serviceStatus == 'systemd_active' ||
        serviceStatus == 'docker_active' ||
        serviceStatus == 'process_running') {
      return true;
    }
    if (panelAvailable) return true;
    return !S.isUnknownServerVersion(installedVersion);
  }

  bool get isFresh =>
      checkedAtMs > 0 &&
      DateTime.now().millisecondsSinceEpoch - checkedAtMs < 15 * 60 * 1000;

  Map<String, dynamic> toJson() => {
    'checkedAtMs': checkedAtMs,
    'isSuccess': isSuccess,
    'arch': arch,
    'serviceStatus': serviceStatus,
    'installedVersion': installedVersion,
    'message': message,
    'panelAvailable': panelAvailable,
    'panelEnabled': panelEnabled,
    'rttMs': rttMs,
    'cpuLoad': cpuLoad,
    'cpuCores': cpuCores,
    'memUsedMb': memUsedMb,
    'memTotalMb': memTotalMb,
    'diskUsedMb': diskUsedMb,
    'diskFreeMb': diskFreeMb,
    'diskTotalMb': diskTotalMb,
    'uptimeSec': uptimeSec,
    'netRxBytes': netRxBytes,
    'netTxBytes': netTxBytes,
    'tlsExpiry': tlsExpiry,
  };

  factory ServerInspectionResult.fromMap(Map<dynamic, dynamic> map) {
    return ServerInspectionResult(
      checkedAtMs: (map['checkedAtMs'] as num?)?.toInt() ?? 0,
      isSuccess: map['isSuccess'] == true,
      arch: map['arch']?.toString() ?? '',
      serviceStatus: map['serviceStatus']?.toString() ?? '',
      installedVersion: map['installedVersion']?.toString() ?? '',
      message: map['message']?.toString() ?? '',
      panelAvailable: map['panelAvailable'] == true,
      panelEnabled: map['panelEnabled'] != false,
      rttMs: (map['rttMs'] as num?)?.toInt() ?? 0,
      cpuLoad: map['cpuLoad']?.toString() ?? '',
      cpuCores: (map['cpuCores'] as num?)?.toInt() ?? 0,
      memUsedMb: (map['memUsedMb'] as num?)?.toInt() ?? 0,
      memTotalMb: (map['memTotalMb'] as num?)?.toInt() ?? 0,
      diskUsedMb: (map['diskUsedMb'] as num?)?.toInt() ?? 0,
      diskFreeMb: (map['diskFreeMb'] as num?)?.toInt() ?? 0,
      diskTotalMb: (map['diskTotalMb'] as num?)?.toInt() ?? 0,
      uptimeSec: (map['uptimeSec'] as num?)?.toInt() ?? 0,
      netRxBytes: (map['netRxBytes'] as num?)?.toInt() ?? 0,
      netTxBytes: (map['netTxBytes'] as num?)?.toInt() ?? 0,
      tlsExpiry: map['tlsExpiry']?.toString() ?? '',
      remoteSecretPath: map['remoteSecretPath']?.toString() ?? '',
      remoteWebUser: map['remoteWebUser']?.toString() ?? '',
      remoteWebPass: map['remoteWebPass']?.toString() ?? '',
      remoteMainPass: map['remoteMainPass']?.toString() ?? '',
      remotePeerPort: (map['remotePeerPort'] as num?)?.toInt() ?? 0,
      remoteWebPort: (map['remoteWebPort'] as num?)?.toInt() ?? 0,
      remoteDocker: map['remoteDocker'] == true,
    );
  }
}

class ServerPortEntry {
  const ServerPortEntry({
    required this.port,
    required this.busy,
    required this.protos,
    required this.holder,
  });

  final int port;
  final bool busy;
  final String protos;
  final String holder;
}

class ServerPortProbeResult {
  const ServerPortProbeResult({
    required this.isSuccess,
    this.ports = const [],
    this.firewall = '',
    this.message = '',
  });

  final bool isSuccess;
  final List<ServerPortEntry> ports;
  final String firewall;
  final String message;
}

class DeployServerConfig {
  DeployServerConfig({
    required this.id,
    this.name = '',
    this.host = '',
    this.sshLogin = 'root',
    this.sshPassword = '',
    this.sshPort = DeployDefaults.defaultSshPort,
    this.peerPort = DeployDefaults.defaultPeerPort,
    this.webPort = DeployDefaults.defaultWebPort,
    this.manualPorts = false,
    this.sshKeysMode = false,
    this.sshPrivateKey = '',
    this.sshKeyPassphrase = '',
    this.sshCertificate = '',
    this.dockerInstall = false,
    this.webPanelEnabled = true,
    this.mainPassword = '',
    this.webLogin = '',
    this.webPass = '',
    this.secretPathUuid = '',
    this.mediaPath = '',
    this.mediaType = '',
    this.serverConfigured = false,
    this.linkedProfileId,
    this.lastInspection,
  });

  final String id;
  String name;
  String host;
  String sshLogin;
  String sshPassword;
  int sshPort;
  int peerPort;
  int webPort;
  bool manualPorts;
  bool sshKeysMode;
  String sshPrivateKey;
  String sshKeyPassphrase;
  String sshCertificate;
  bool dockerInstall;
  bool webPanelEnabled;
  String mainPassword;
  String webLogin;
  String webPass;
  String secretPathUuid;
  String mediaPath;
  String mediaType;
  bool serverConfigured;
  int? linkedProfileId;
  ServerInspectionResult? lastInspection;

  bool get deployed =>
      serverConfigured || (lastInspection?.confirmsDeployment ?? false);

  bool get sshAuthReady =>
      sshLogin.trim().isNotEmpty &&
      (sshKeysMode ? sshPrivateKey.trim().isNotEmpty : sshPassword.isNotEmpty);

  DeployServerConfig copy() => DeployServerConfig(
    id: id,
    name: name,
    host: host,
    sshLogin: sshLogin,
    sshPassword: sshPassword,
    sshPort: sshPort,
    peerPort: peerPort,
    webPort: webPort,
    manualPorts: manualPorts,
    sshKeysMode: sshKeysMode,
    sshPrivateKey: sshPrivateKey,
    sshKeyPassphrase: sshKeyPassphrase,
    sshCertificate: sshCertificate,
    dockerInstall: dockerInstall,
    webPanelEnabled: webPanelEnabled,
    mainPassword: mainPassword,
    webLogin: webLogin,
    webPass: webPass,
    secretPathUuid: secretPathUuid,
    mediaPath: mediaPath,
    mediaType: mediaType,
    serverConfigured: serverConfigured,
    linkedProfileId: linkedProfileId,
    lastInspection: lastInspection,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'host': host,
    'sshLogin': sshLogin,
    'sshPassword': sshPassword,
    'sshPort': sshPort,
    'peerPort': peerPort,
    'webPort': webPort,
    'manualPorts': manualPorts,
    'sshKeysMode': sshKeysMode,
    'sshPrivateKey': sshPrivateKey,
    'sshKeyPassphrase': sshKeyPassphrase,
    'sshCertificate': sshCertificate,
    'dockerInstall': dockerInstall,
    'webPanelEnabled': webPanelEnabled,
    'mainPassword': mainPassword,
    'webLogin': webLogin,
    'webPass': webPass,
    'secretPathUuid': secretPathUuid,
    'mediaPath': mediaPath,
    'mediaType': mediaType,
    'serverConfigured': serverConfigured,
    'linkedProfileId': linkedProfileId,
    'lastInspection': lastInspection?.toJson(),
  };

  factory DeployServerConfig.fromJson(Map<String, dynamic> j) {
    final inspRaw = j['lastInspection'];
    return DeployServerConfig(
      id: j['id']?.toString() ?? '',
      name: j['name']?.toString() ?? '',
      host: j['host']?.toString() ?? '',
      sshLogin: j['sshLogin']?.toString() ?? 'root',
      sshPassword: j['sshPassword']?.toString() ?? '',
      sshPort: (j['sshPort'] as num?)?.toInt() ?? DeployDefaults.defaultSshPort,
      peerPort:
          (j['peerPort'] as num?)?.toInt() ?? DeployDefaults.defaultPeerPort,
      webPort: (j['webPort'] as num?)?.toInt() ?? DeployDefaults.defaultWebPort,
      manualPorts: j['manualPorts'] == true,
      sshKeysMode: j['sshKeysMode'] == true,
      sshPrivateKey: j['sshPrivateKey']?.toString() ?? '',
      sshKeyPassphrase: j['sshKeyPassphrase']?.toString() ?? '',
      sshCertificate: j['sshCertificate']?.toString() ?? '',
      dockerInstall: j['dockerInstall'] == true,
      webPanelEnabled: j['webPanelEnabled'] != false,
      mainPassword: j['mainPassword']?.toString() ?? '',
      webLogin: j['webLogin']?.toString() ?? '',
      webPass: j['webPass']?.toString() ?? '',
      secretPathUuid: j['secretPathUuid']?.toString() ?? '',
      mediaPath: j['mediaPath']?.toString() ?? '',
      mediaType: j['mediaType']?.toString() ?? '',
      serverConfigured: j['serverConfigured'] == true,
      linkedProfileId: (j['linkedProfileId'] as num?)?.toInt(),
      lastInspection: inspRaw is Map
          ? ServerInspectionResult.fromMap(inspRaw)
          : null,
    );
  }
}

class DeployService extends ChangeNotifier {
  DeployService._();

  static final DeployService instance = DeployService._();
  factory DeployService() => instance;

  static const MethodChannel _channel = MethodChannel('csqttr/deploy');
  static const EventChannel _events = EventChannel('csqttr/deploy_events');
  static const MethodChannel _mediaChannel = MethodChannel('csqttr/media');

  /// Test hook overriding storage directory.
  static Directory? Function()? dirOverrideForTest;

  bool _initialized = false;
  String? _supportDir;
  StreamSubscription<dynamic>? _eventSub;

  final List<DeployServerConfig> _servers = [];
  String? _activeServerId;
  String _bundledVersion = '';

  bool _isDeploying = false;
  double _deployProgress = 0.0;
  String _currentStep = '';
  String _lastResult = '';
  String _lastFailureHint = '';

  bool _isInspecting = false;
  bool _isPlanning = false;
  bool _isChangingSecretPath = false;
  String _changeSecretPathStage = '';
  final Map<String, ServerInspectionResult> _liveInspections = {};
  final Map<String, int> _lastAutoInspectAttemptMs = {};

  List<DeployServerConfig> get servers => List.unmodifiable(_servers);
  String? get activeServerId => _activeServerId;
  String get bundledVersion => _bundledVersion;
  bool get isDeploying => _isDeploying;
  double get deployProgress => _deployProgress;
  String get currentStep => _currentStep;
  String get lastResult => _lastResult;
  String get lastFailureHint => _lastFailureHint;
  bool get isInspecting => _isInspecting;
  bool get isPlanning => _isPlanning;
  bool get isChangingSecretPath => _isChangingSecretPath;
  String get changeSecretPathStage => _changeSecretPathStage;
  bool get actionsBusy =>
      _isDeploying || _isInspecting || _isPlanning || _isChangingSecretPath;

  DeployServerConfig? get activeServer {
    if (_servers.isEmpty) return null;
    if (_activeServerId != null) {
      for (final s in _servers) {
        if (s.id == _activeServerId) return s;
      }
    }
    return _servers.first;
  }

  ServerInspectionResult? liveInspectionFor(String serverId) =>
      _liveInspections[serverId];

  static String newUuid() {
    // Standard v4-shaped UUID without external dependency.
    final hex = List.generate(32, (i) {
      final v = (DateTime.now().microsecondsSinceEpoch + i * 2654435761) & 0xf;
      if (i == 12) return '4';
      if (i == 16) return ((v & 0x3) | 0x8).toRadixString(16);
      return v.toRadixString(16);
    }).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  static String newRandomUuid() {
    final p = generate16CharPassword() + generate16CharPassword();
    final bytes = p.codeUnits;
    String hexAt(int idx) =>
        (bytes[idx % bytes.length] & 0xff).toRadixString(16).padLeft(2, '0');
    final h = List.generate(16, hexAt).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-4${h.substring(13, 16)}-'
        'a${h.substring(17, 20)}-${h.substring(20, 32)}';
  }

  File get _storeFile {
    final override = dirOverrideForTest?.call();
    if (override != null) {
      return File(
        '${override.path}${Platform.pathSeparator}deploy_servers.json',
      );
    }
    final base = _supportDir ?? Directory.systemTemp.path;
    return File(
      '$base${Platform.pathSeparator}csqttr${Platform.pathSeparator}deploy_servers.json',
    );
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    if (Platform.isAndroid) {
      try {
        _supportDir = (await getApplicationSupportDirectory()).path;
      } catch (_) {}
    }

    await _loadFromDisk();

    if (Platform.isAndroid) {
      ServerMediaCache.instance.prewarmServers(_servers);
      try {
        final v = await _channel.invokeMethod<String>('bundledVersion');
        if (v != null && v.isNotEmpty) _bundledVersion = v;
      } catch (_) {}
      try {
        final st = await _channel.invokeMethod<Map<dynamic, dynamic>>(
          'getState',
        );
        if (st != null) _applyNativeState(st);
      } catch (_) {}
      _eventSub ??= _events.receiveBroadcastStream().listen((event) {
        if (event is! Map) return;
        final type = event['type']?.toString();
        if (type == 'progress') {
          _deployProgress = (event['progress'] as num?)?.toDouble() ?? 0.0;
          _currentStep = event['step']?.toString() ?? '';
          notifyListeners();
        } else if (type == 'state') {
          _applyNativeState(event);
          notifyListeners();
        } else if (type == 'log') {
          final msg = event['message']?.toString() ?? '';
          if (msg.isNotEmpty) LogService().add('[DEPLOY] $msg');
        }
      });
    }
    notifyListeners();
  }

  void _applyNativeState(Map<dynamic, dynamic> map) {
    _isDeploying = map['isDeploying'] == true;
    _deployProgress = (map['progress'] as num?)?.toDouble() ?? _deployProgress;
    _currentStep = map['currentStep']?.toString() ?? _currentStep;
    _lastResult = map['lastResult']?.toString() ?? _lastResult;
    _lastFailureHint = map['lastFailureHint']?.toString() ?? _lastFailureHint;
  }

  Future<void> _loadFromDisk() async {
    try {
      final f = _storeFile;
      if (!await f.exists()) return;
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is! Map) return;
      _activeServerId = decoded['activeServerId']?.toString();
      final list = decoded['servers'] as List<dynamic>? ?? const [];
      _servers
        ..clear()
        ..addAll(
          list
              .whereType<Map<String, dynamic>>()
              .map(DeployServerConfig.fromJson)
              .where((s) => s.id.isNotEmpty),
        );
    } catch (_) {}
  }

  Future<void> _persist() async {
    try {
      final f = _storeFile;
      await f.parent.create(recursive: true);
      await f.writeAsString(
        jsonEncode({
          'activeServerId': _activeServerId,
          'servers': _servers.map((s) => s.toJson()).toList(),
        }),
        flush: true,
      );
    } catch (_) {}
  }

  Future<void> selectServer(String id) async {
    if (_activeServerId == id) return;
    _activeServerId = id;
    await _persist();
    notifyListeners();
  }

  Future<DeployServerConfig> saveServer(DeployServerConfig config) async {
    if (config.secretPathUuid.trim().isEmpty) {
      config.secretPathUuid = newRandomUuid();
    }
    final idx = _servers.indexWhere((s) => s.id == config.id);
    if (idx >= 0) {
      final prev = _servers[idx];
      if (prev.host != config.host) {
        config.serverConfigured = false;
        config.lastInspection = null;
        _liveInspections.remove(config.id);
      }
      _servers[idx] = config;
    } else {
      _servers.add(config);
    }
    _activeServerId = config.id;
    await _persist();
    notifyListeners();
    return config;
  }

  Future<void> deleteServerFromApp(String id) async {
    final removed = _servers.cast<DeployServerConfig?>().firstWhere(
      (s) => s?.id == id,
      orElse: () => null,
    );
    if (removed != null && removed.mediaPath.isNotEmpty && Platform.isAndroid) {
      unawaited(ServerMediaCache.instance.release(removed.mediaPath));
      unawaited(
        _mediaChannel.invokeMethod('deleteMedia', {'path': removed.mediaPath}),
      );
    }
    _servers.removeWhere((s) => s.id == id);
    _liveInspections.remove(id);
    _lastAutoInspectAttemptMs.remove(id);
    if (_servers.isEmpty && !_isDeploying) {
      _lastResult = '';
      _lastFailureHint = '';
    }
    if (_activeServerId == id) {
      _activeServerId = _servers.isNotEmpty ? _servers.first.id : null;
    }
    await _persist();
    notifyListeners();
  }

  Future<bool> pickServerMedia(DeployServerConfig server) async {
    if (!Platform.isAndroid) return false;
    final prevPath = server.mediaPath;
    final res = await _mediaChannel.invokeMethod<Map<dynamic, dynamic>>(
      'pickMedia',
      {'serverId': server.id},
    );
    if (res == null) return false;
    final path = res['path']?.toString() ?? '';
    final type = res['type']?.toString() ?? '';
    if (path.isEmpty || type.isEmpty) return false;
    if (prevPath.isNotEmpty && prevPath != path) {
      unawaited(ServerMediaCache.instance.release(prevPath));
    }
    server
      ..mediaPath = path
      ..mediaType = type;
    if (type == 'video') {
      unawaited(ServerMediaCache.instance.ensurePrepared(path));
    }
    await _persist();
    notifyListeners();
    return true;
  }

  Future<void> clearServerMedia(DeployServerConfig server) async {
    final prev = server.mediaPath;
    server
      ..mediaPath = ''
      ..mediaType = '';
    if (prev.isNotEmpty && Platform.isAndroid) {
      unawaited(ServerMediaCache.instance.release(prev));
      try {
        await _mediaChannel.invokeMethod('deleteMedia', {'path': prev});
      } catch (_) {}
    }
    await _persist();
    notifyListeners();
  }

  Future<void> maybeAutoInspectActive() async {
    final s = activeServer;
    if (s == null || !Platform.isAndroid) return;
    if (s.host.trim().isEmpty || !s.sshAuthReady || actionsBusy) return;
    final last = s.lastInspection;
    if (last != null && last.isFresh) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final prevAttempt = _lastAutoInspectAttemptMs[s.id] ?? 0;
    if (now - prevAttempt < 15 * 60 * 1000) return;
    _lastAutoInspectAttemptMs[s.id] = now;
    await inspectServer(s);
  }

  Future<ServerInspectionResult?> inspectServer(
    DeployServerConfig server,
  ) async {
    if (!Platform.isAndroid || actionsBusy) return null;
    _isInspecting = true;
    notifyListeners();
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'inspectServer',
        _sshArgs(server)..addAll({
          'webPort': server.manualPorts
              ? server.webPort
              : DeployDefaults.defaultWebPort,
          'panelSecretPath': server.secretPathUuid,
        }),
      );
      if (raw == null) return null;
      final res = ServerInspectionResult.fromMap(raw);
      _liveInspections[server.id] = res;
      if (res.isSuccess) {
        server.lastInspection = res;
        server.serverConfigured = res.confirmsDeployment;
        if (res.confirmsDeployment) {
          server.webPanelEnabled = res.panelEnabled;
          if (res.serviceStatus == 'docker_active' || res.remoteDocker) {
            server.dockerInstall = true;
          } else if (res.serviceStatus == 'systemd_active') {
            server.dockerInstall = false;
          }
          if (res.panelEnabled) {
            if (res.remoteSecretPath.isNotEmpty) {
              server.secretPathUuid = res.remoteSecretPath;
            }
            if (server.webLogin.trim().isEmpty &&
                res.remoteWebUser.isNotEmpty) {
              server.webLogin = res.remoteWebUser;
            }
            if (server.webPass.trim().isEmpty && res.remoteWebPass.isNotEmpty) {
              server.webPass = res.remoteWebPass;
            }
          }
          if (server.mainPassword.trim().isEmpty &&
              res.remoteMainPass.isNotEmpty) {
            server.mainPassword = res.remoteMainPass;
          }
          if (!server.manualPorts &&
              ((res.remotePeerPort > 0 &&
                      res.remotePeerPort != DeployDefaults.defaultPeerPort) ||
                  (res.remoteWebPort > 0 &&
                      res.remoteWebPort != DeployDefaults.defaultWebPort))) {
            server.manualPorts = true;
            if (res.remotePeerPort > 0) server.peerPort = res.remotePeerPort;
            if (res.remoteWebPort > 0) server.webPort = res.remoteWebPort;
          }
        }
        await _persist();
      }
      return res;
    } finally {
      _isInspecting = false;
      notifyListeners();
    }
  }

  Future<ServerInventory> checkInventory(DeployServerConfig server) async {
    if (!Platform.isAndroid) {
      throw StateError('Deploy is supported on Android');
    }
    _isPlanning = true;
    notifyListeners();
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'checkServer',
        _sshArgs(server),
      );
      if (raw == null) {
        throw StateError('Empty inventory response');
      }
      return ServerInventory.fromMap(raw);
    } finally {
      _isPlanning = false;
      notifyListeners();
    }
  }

  Future<({bool success, String result})> runDeploy({
    required DeployServerConfig server,
    required DeployActionMode mode,
    required DeployInstance instance,
    required int peerPort,
    required int webPort,
    required bool installInDocker,
    required String mainPass,
    required String webLogin,
    required String webPass,
    bool enableWebPanel = true,
  }) async {
    if (!Platform.isAndroid) {
      return (success: false, result: 'Deploy is supported on Android');
    }
    if (enableWebPanel && server.secretPathUuid.trim().isEmpty) {
      server.secretPathUuid = newRandomUuid();
    }
    server.mainPassword = mainPass;
    server.webLogin = enableWebPanel ? webLogin : '';
    server.webPass = enableWebPanel ? webPass : '';
    server.dockerInstall = installInDocker;
    server.webPanelEnabled = enableWebPanel;
    await _persist();

    Future<Map<dynamic, dynamic>?> invokeOnce({
      required bool seedWebEnv,
      required bool seedOverrides,
    }) {
      return _channel.invokeMethod<Map<dynamic, dynamic>>(
        'startDeploy',
        _sshArgs(server)..addAll({
          'mainPass': mainPass,
          'webLogin': webLogin,
          'webPass': webPass,
          'peerPort': peerPort,
          'webPort': webPort,
          'installInDocker': installInDocker,
          'secretPath':
              (!enableWebPanel ||
                  (mode == DeployActionMode.update && !seedWebEnv))
              ? ''
              : server.secretPathUuid,
          'mode': mode.wire,
          'instance': instance.wire,
          'seedWebEnv': seedWebEnv,
          'seedDeployOverrides': seedOverrides,
          'enableWebPanel': enableWebPanel,
        }),
      );
    }

    var raw = await invokeOnce(seedWebEnv: false, seedOverrides: false);
    var ok = raw?['success'] == true;
    var msg = raw?['result']?.toString() ?? '';
    final hint = raw?['hint']?.toString() ?? '';

    if (!ok &&
        mode == DeployActionMode.update &&
        (hint == 'missing_web_env' || hint == 'missing_deploy_overrides')) {
      raw = await invokeOnce(
        seedWebEnv: hint == 'missing_web_env',
        seedOverrides: hint == 'missing_deploy_overrides',
      );
      ok = raw?['success'] == true;
      msg = raw?['result']?.toString() ?? msg;
    }

    if (ok) {
      server.serverConfigured = true;
      server.peerPort = peerPort;
      server.webPort = webPort;
      server.webPanelEnabled = enableWebPanel;
      if (peerPort != DeployDefaults.defaultPeerPort ||
          (enableWebPanel && webPort != DeployDefaults.defaultWebPort)) {
        server.manualPorts = true;
      }
      final ver = comparableServerVersion(_bundledVersion);
      if (ver.isNotEmpty) {
        final deployed = ServerInspectionResult(
          checkedAtMs: DateTime.now().millisecondsSinceEpoch,
          isSuccess: true,
          arch: server.lastInspection?.arch ?? '',
          serviceStatus: installInDocker ? 'docker_active' : 'systemd_active',
          installedVersion: ver,
          message: installInDocker ? 'docker_active' : 'systemd_active',
          panelAvailable: enableWebPanel,
          panelEnabled: enableWebPanel,
        );
        server.lastInspection = deployed;
        _liveInspections[server.id] = deployed;
      }
      if (mode != DeployActionMode.update) {
        await _syncLinkedClientProfile(server, peerPort, mainPass);
      }
      await _persist();
      notifyListeners();
    }
    return (success: ok, result: msg);
  }

  Future<void> _syncLinkedClientProfile(
    DeployServerConfig server,
    int peerPort,
    String mainPass,
  ) async {
    final profiles = await DbService.getProfiles();
    ServerProfile? existing;
    if (server.linkedProfileId != null) {
      for (final p in profiles) {
        if (p.id == server.linkedProfileId) {
          existing = p;
          break;
        }
      }
    }
    existing ??= profiles.cast<ServerProfile?>().firstWhere(
      (p) => p != null && p.ip == server.host.trim() && p.port == peerPort,
      orElse: () => null,
    );

    final target =
        existing ??
        ServerProfile(
          name: server.name.trim().isNotEmpty
              ? server.name.trim()
              : server.host.trim(),
          ip: server.host.trim(),
          port: peerPort,
          password: mainPass,
          power: 30,
        );
    target.ip = server.host.trim();
    target.port = peerPort;
    target.password = mainPass;
    if (server.name.trim().isNotEmpty) {
      target.name = server.name.trim();
    }
    await DbService.saveProfile(target);
    server.linkedProfileId = target.id;
    await DbService.updateSettings((s) => s..activeProfileId = target.id);
  }

  Future<({bool success, String result})> runUninstall({
    required DeployServerConfig server,
    required FoundServer target,
  }) async {
    if (!Platform.isAndroid) {
      return (success: false, result: 'Uninstall is supported on Android');
    }
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'startUninstall',
      _sshArgs(server)..addAll({
        'peerPort': target.peerPortOrDefault,
        'instance': target.deployInstance.wire,
      }),
    );
    final ok = raw?['success'] == true;
    final msg = raw?['result']?.toString() ?? '';
    return (success: ok, result: msg);
  }

  Future<void> markUninstalled(DeployServerConfig server) async {
    server.serverConfigured = false;
    server.lastInspection = null;
    _liveInspections.remove(server.id);
    await _persist();
    notifyListeners();
  }

  Future<({String user, String pass})?> readPanelCredentials(
    DeployServerConfig server,
  ) async {
    if (!Platform.isAndroid) return null;
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'readPanelCredentials',
      _sshArgs(server),
    );
    if (raw == null) return null;
    final u = raw['webUser']?.toString() ?? '';
    final p = raw['webPass']?.toString() ?? '';
    if (u.isEmpty || p.isEmpty) return null;
    return (user: u, pass: p);
  }

  Future<({bool success, String message})> restartService(
    DeployServerConfig server,
  ) => controlService(server, 'restart');

  Future<({bool success, String message})> controlService(
    DeployServerConfig server,
    String action,
  ) async {
    if (!Platform.isAndroid) {
      return (success: false, message: 'Supported on Android');
    }
    final isDocker =
        (server.lastInspection?.serviceStatus == 'docker_active') ||
        server.dockerInstall;
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'controlService',
      _sshArgs(server)..addAll({'action': action, 'isDocker': isDocker}),
    );
    final ok = raw?['success'] == true;
    final msg = raw?['message']?.toString() ?? '';
    if (ok) {
      final prev = _liveInspections[server.id] ?? server.lastInspection;
      if (prev != null) {
        final nextStatus = action == 'stop'
            ? 'inactive'
            : (isDocker ? 'docker_active' : 'systemd_active');
        final updated = ServerInspectionResult(
          checkedAtMs: DateTime.now().millisecondsSinceEpoch,
          isSuccess: true,
          arch: prev.arch,
          serviceStatus: nextStatus,
          installedVersion: prev.installedVersion,
          message: nextStatus,
          panelAvailable: action != 'stop' && prev.panelAvailable,
          panelEnabled: prev.panelEnabled,
          rttMs: prev.rttMs,
          cpuLoad: prev.cpuLoad,
          cpuCores: prev.cpuCores,
          memUsedMb: prev.memUsedMb,
          memTotalMb: prev.memTotalMb,
          diskUsedMb: prev.diskUsedMb,
          diskFreeMb: prev.diskFreeMb,
          diskTotalMb: prev.diskTotalMb,
          uptimeSec: prev.uptimeSec,
          netRxBytes: prev.netRxBytes,
          netTxBytes: prev.netTxBytes,
          tlsExpiry: prev.tlsExpiry,
        );
        server.lastInspection = updated;
        _liveInspections[server.id] = updated;
        await _persist();
        notifyListeners();
      }
    }
    return (success: ok, message: msg);
  }

  Future<({bool success, String logs})> fetchServiceLogs(
    DeployServerConfig server, {
    int lines = 120,
    String source = 'service',
  }) async {
    if (!Platform.isAndroid) {
      return (success: false, logs: 'Supported on Android');
    }
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'fetchServiceLogs',
      _sshArgs(server)..addAll({'lines': lines, 'source': source}),
    );
    return (
      success: raw?['success'] == true,
      logs: raw?['logs']?.toString() ?? '',
    );
  }

  Future<ServerPortProbeResult> checkPorts(DeployServerConfig server) async {
    if (!Platform.isAndroid) {
      return const ServerPortProbeResult(
        isSuccess: false,
        message: 'Supported on Android',
      );
    }
    final peerPort = server.manualPorts
        ? server.peerPort
        : DeployDefaults.defaultPeerPort;
    final webPort = server.manualPorts
        ? server.webPort
        : DeployDefaults.defaultWebPort;
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'checkPorts',
      _sshArgs(server)..addAll({'peerPort': peerPort, 'webPort': webPort}),
    );
    if (raw == null || raw['isSuccess'] != true) {
      return ServerPortProbeResult(
        isSuccess: false,
        message: raw?['message']?.toString() ?? 'Failed to check ports',
      );
    }
    final rawPorts = raw['ports'] as List<dynamic>? ?? const [];
    final entries = rawPorts
        .whereType<Map<dynamic, dynamic>>()
        .map((p) {
          return ServerPortEntry(
            port: (p['port'] as num?)?.toInt() ?? 0,
            busy: p['busy'] == true,
            protos: p['protos']?.toString() ?? '',
            holder: p['holder']?.toString() ?? '',
          );
        })
        .where((e) => e.port > 0)
        .toList();
    return ServerPortProbeResult(
      isSuccess: true,
      ports: entries,
      firewall: raw['firewall']?.toString() ?? '',
    );
  }

  Future<({bool success, String message})> renewTlsCert(
    DeployServerConfig server,
  ) async {
    if (!Platform.isAndroid) {
      return (success: false, message: 'Supported on Android');
    }
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'renewTlsCert',
      _sshArgs(server),
    );
    return (
      success: raw?['success'] == true,
      message: raw?['message']?.toString() ?? '',
    );
  }

  Future<void> clearHostKey(DeployServerConfig server) async {
    if (!Platform.isAndroid) return;
    final port = server.manualPorts
        ? server.sshPort
        : DeployDefaults.defaultSshPort;
    await _channel.invokeMethod('clearHostKey', {
      'host': server.host.trim(),
      'port': port,
    });
  }

  Future<({bool success, bool cancelled})> exportBackup(
    DeployServerConfig server,
  ) async {
    if (!Platform.isAndroid) return (success: false, cancelled: false);
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'exportBackup',
      _sshArgs(server),
    );
    return (
      success: raw?['success'] == true,
      cancelled: raw?['cancelled'] == true,
    );
  }

  Future<({bool success, bool cancelled, String message})> pickAndRestoreBackup(
    DeployServerConfig server,
  ) async {
    if (!Platform.isAndroid) {
      return (
        success: false,
        cancelled: false,
        message: 'Supported on Android',
      );
    }
    final bytes = await _channel.invokeMethod<Uint8List>('pickBackupToRestore');
    if (bytes == null) {
      return (success: false, cancelled: true, message: '');
    }
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'restoreBackup',
      _sshArgs(server)..addAll({'bytes': bytes}),
    );
    return (
      success: raw?['success'] == true,
      cancelled: false,
      message: raw?['message']?.toString() ?? '',
    );
  }

  Future<String?> connectToServer(DeployServerConfig server) async {
    if (server.host.trim().isEmpty || server.mainPassword.trim().isEmpty) {
      return S.mobDeployConnectNeedPass;
    }
    final peerPort = server.manualPorts
        ? server.peerPort
        : DeployDefaults.defaultPeerPort;
    await _syncLinkedClientProfile(
      server,
      peerPort,
      server.mainPassword.trim(),
    );
    await _persist();
    notifyListeners();
    if (ConnectService().state == ConnectState.disconnected) {
      return ConnectService().toggle();
    }
    return null;
  }

  Future<String?> buildShareLink(
    DeployServerConfig server, {
    required int power,
    bool encrypted = true,
  }) async {
    if (server.host.trim().isEmpty || server.mainPassword.trim().isEmpty) {
      return null;
    }
    final peerPort = server.manualPorts
        ? server.peerPort
        : DeployDefaults.defaultPeerPort;
    final open =
        'csqtt://connect?v=2&host=${Uri.encodeComponent(server.host.trim())}'
        '&peer=$peerPort&password=${Uri.encodeComponent(server.mainPassword.trim())}'
        '&power=${power.clamp(1, 100)}';
    if (!encrypted) return open;
    return CsqttLinkCrypto.encrypt(open);
  }

  Future<({bool success, String message})> changeSecretPath(
    DeployServerConfig server,
  ) async {
    if (!Platform.isAndroid || actionsBusy) {
      return (success: false, message: '');
    }
    _isChangingSecretPath = true;
    _changeSecretPathStage = '';
    notifyListeners();
    try {
      final candidate = newRandomUuid();
      final webPort = server.manualPorts
          ? server.webPort
          : DeployDefaults.defaultWebPort;
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'changeSecretPath',
        _sshArgs(server)
          ..addAll({'webPort': webPort, 'newSecretPath': candidate}),
      );
      final ok = raw?['success'] == true;
      final msg = raw?['message']?.toString() ?? '';
      if (ok) {
        server.secretPathUuid = candidate;
        server.serverConfigured = true;
        final prev = server.lastInspection;
        final updated = ServerInspectionResult(
          checkedAtMs: DateTime.now().millisecondsSinceEpoch,
          isSuccess: true,
          arch: prev?.arch ?? '',
          serviceStatus: prev?.serviceStatus ?? '',
          installedVersion: prev?.installedVersion ?? '',
          message: prev?.message ?? '',
          panelAvailable: true,
        );
        server.lastInspection = updated;
        _liveInspections[server.id] = updated;
        await _persist();
      }
      return (success: ok, message: msg);
    } catch (e) {
      return (success: false, message: e.toString());
    } finally {
      _isChangingSecretPath = false;
      _changeSecretPathStage = '';
      notifyListeners();
    }
  }

  Future<void> cancelDeploy() async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod('cancelDeploy');
  }

  Future<void> clearResult() async {
    _lastResult = '';
    _lastFailureHint = '';
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('clearResult');
      } catch (_) {}
    }
    notifyListeners();
  }

  Map<String, dynamic> _sshArgs(DeployServerConfig server) {
    final port = server.manualPorts
        ? server.sshPort
        : DeployDefaults.defaultSshPort;
    return <String, dynamic>{
      'host': server.host.trim(),
      'user': server.sshLogin.trim(),
      'pass': server.sshKeysMode ? '' : server.sshPassword,
      'port': port,
      'privateKey': server.sshKeysMode ? server.sshPrivateKey : '',
      'keyPassphrase': server.sshKeysMode ? server.sshKeyPassphrase : '',
      'certificate': server.sshKeysMode ? server.sshCertificate : '',
    };
  }
}
