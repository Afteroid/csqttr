// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../l10n/app_locale.dart';
import '../models/app_settings.dart';
import '../src/rust/api/simple.dart' as rust;
import '../src/rust/frb_generated.dart';
import 'android_vpn.dart';
import 'captcha.dart';
import 'db.dart';
import 'import.dart';
import 'logs.dart';
import 'tunnel_traffic.dart';
import 'turn_subnets.dart';
import 'vk/auto_calls.dart';
import 'vk/token.dart';
import 'wifi_auto_pause.dart';
import 'worker_limits.dart';

enum ConnectState { disconnected, connecting, connected, disconnecting }

class ConnectStats {
  const ConnectStats({
    this.activeWorkers = 0,
    this.bytesUp = 0,
    this.bytesDown = 0,
  });

  final int activeWorkers;
  final int bytesUp;
  final int bytesDown;

  bool get isConnected => activeWorkers > 0;
}

String parseCustomVpnDnsIps(String? setting) {
  final raw = (setting ?? '').trim();
  if (!raw.startsWith('custom:')) return '';
  return raw.substring(7).trim();
}

String? normalizeCustomVpnDnsList(String input) {
  final parts = input
      .split(RegExp(r'[,;\s\n\r]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  if (parts.isEmpty || parts.length > 4) return null;
  for (final p in parts) {
    final addr = InternetAddress.tryParse(p);
    if (addr == null || addr.type != InternetAddressType.IPv4) {
      return null;
    }
  }
  return parts.join(',');
}

String resolveEffectiveTunDns(String? setting, String serverDns) {
  final raw = (setting ?? 'default').trim();
  switch (raw) {
    case 'cloudflare':
      return '1.1.1.1,1.0.0.1';
    case 'google':
      return '8.8.8.8,8.8.4.4';
    case 'quad9':
      return '9.9.9.9,149.112.112.112';
    default:
      if (raw.startsWith('custom:')) {
        final normalized = normalizeCustomVpnDnsList(raw.substring(7));
        if (normalized != null && normalized.isNotEmpty) {
          return normalized;
        }
      }
      return serverDns;
  }
}

class ConnectService extends ChangeNotifier {
  ConnectService._();

  static final ConnectService _instance = ConnectService._();

  factory ConnectService() => _instance;

  static const String _defaultClientIds = '8202606,6287487';
  static const String _listen = '127.0.0.1:9000';
  static const String _eventPrefix = '__CSQTT_EVENT__|';

  ConnectState _state = ConnectState.disconnected;

  ConnectState get state => _state;

  ConnectStats _stats = const ConnectStats();

  ConnectStats get stats => _stats;

  String? _lastError;

  String? get lastError => _lastError;

  DateTime? _connectedAt;

  DateTime? get connectedAt => _connectedAt;

  bool _tunReady = false;
  final TunnelTrafficTracker _traffic = TunnelTrafficTracker();
  TunnelTraffic get traffic => _traffic.state;
  int _sessionId = 0;

  String? _lastServerNotice;
  String? get lastServerNotice => _lastServerNotice;

  bool _isPaused = false;
  bool get isPaused => _isPaused;

  String? _activeTunIp;
  String? _activeTunDns;

  void setPaused(bool paused) {
    if (_isPaused == paused) return;
    _isPaused = paused;
    if (_clientRunning) {
      rust.setClientPaused(paused: paused);
    }
    notifyListeners();
  }

  Future<void> reloadAndroidRouting() async {
    if (!Platform.isAndroid || _state != ConnectState.connected) return;
    final ip = _activeTunIp;
    final dns = _activeTunDns;
    if (ip == null || dns == null) return;
    final s = await DbService.getSettings();
    _activeSettings = s;
    final isWhitelist = s.zAppWhitelist;
    final rawApps = isWhitelist ? s.zWhitelistApps : s.zExcludedApps;
    final appList = rawApps
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final directIps = s.zDirectIps
        .split(RegExp(r'[,;\s\n\r]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final effectiveDns = resolveEffectiveTunDns(s.zzVpnDns, dns);
    await AndroidVpn.reloadRouting(
      clientIp: ip,
      dns: effectiveDns,
      tunUds: AndroidVpn.tunUdsName,
      isWhitelist: isWhitelist,
      appList: appList,
      ipIsWhitelist: s.zIpWhitelist,
      directIps: directIps,
    );
  }

  void _log(String line) => LogService().add(line);

  void _setState(ConnectState value) {
    if (_state == value) return;
    final previous = _state;
    _state = value;
    if (value == ConnectState.connected) {
      _connectedAt ??= DateTime.now();
      if (Platform.isAndroid) {
        WifiAutoPauseService().onTunnelConnected();
      }
    } else if (value == ConnectState.disconnected) {
      _connectedAt = null;
      _isPaused = false;
      _traffic.endSession(_sessionId);
      if (Platform.isAndroid) {
        WifiAutoPauseService().onTunnelStopped();
      }
    }
    if (value == ConnectState.connected || value == ConnectState.disconnected) {
      _connectWatchdog?.cancel();
      _connectWatchdog = null;
    }
    // [FOCSQ] Watchdog «Отключение…»: ядро может не дойти до STOPPED
    // (зависшая финализация/задача) — без таймера UI залипал навсегда.
    if (value != ConnectState.disconnecting) {
      _disconnectWatchdog?.cancel();
      _disconnectWatchdog = null;
    } else {
      _armDisconnectWatchdog();
    }
    switch (value) {
      case ConnectState.connecting:
        _log(S.logConnecting);
      case ConnectState.connected:
        _log(S.logConnected(_stats.activeWorkers));
      case ConnectState.disconnecting:
        _log(S.logDisconnecting);
      case ConnectState.disconnected:
        if (previous != ConnectState.disconnected) {
          _log(S.logDisconnected);
        }
    }
    notifyListeners();
  }

  Timer? _connectWatchdog;
  static const Duration _connectWatchdogTimeout = Duration(seconds: 60);

  Timer? _disconnectWatchdog;
  static const Duration _disconnectWatchdogTimeout = Duration(seconds: 30);

  void _armDisconnectWatchdog() {
    _disconnectWatchdog?.cancel();
    _disconnectWatchdog = Timer(
      _disconnectWatchdogTimeout,
      _onDisconnectTimeout,
    );
  }

  Future<void> _onDisconnectTimeout() async {
    if (_state != ConnectState.disconnecting) return;
    _disconnectWatchdog = null;
    _log(S.logCoreNoStop(_disconnectWatchdogTimeout.inSeconds));
    _coreRun = null;
    _clientRunning = false;
    _tunReady = false;
    _stats = const ConnectStats();
    _setState(ConnectState.disconnected);
  }

  void _restartConnectWatchdog() {
    if (_state != ConnectState.connecting) return;
    _connectWatchdog?.cancel();
    _connectWatchdog = Timer(_connectWatchdogTimeout, _onConnectTimeout);
  }

  Future<void> _onConnectTimeout() async {
    if (_state != ConnectState.connecting) return;
    _connectWatchdog = null;
    _lastError = S.connectWatchdog(_connectWatchdogTimeout.inSeconds);
    _log('[CONNECT] ${_lastError!}');

    await stop();
    await waitForExit();
    if (_state != ConnectState.disconnected) {
      _log(S.logCoreNoCancel);
      _coreRun = null;
      _clientRunning = false;
      _setState(ConnectState.disconnected);
    }
  }

  bool _rustReady = false;

  Future<void>? _rustInitFuture;
  StreamSubscription<String>? _coreLogSub;
  StreamSubscription<String>? _androidVpnSub;
  Future<void>? _coreRun;
  bool _clientRunning = false;
  AppSettings? _activeSettings;

  final List<String> _autoCallIds = [];
  String? _autoApiToken;
  VkAutoCallsManager? _callsManager;
  Timer? _webTurnRefreshTimer;
  bool _webTurnRefreshInFlight = false;

  void _stopWebTurnRefresh() {
    _webTurnRefreshTimer?.cancel();
    _webTurnRefreshTimer = null;
    _webTurnRefreshInFlight = false;
  }

  void _startWebTurnRefresh(String provider, int attempt) {
    _stopWebTurnRefresh();
    if (!Platform.isAndroid || (provider != 'dion' && provider != 'max')) {
      return;
    }
    _webTurnRefreshTimer = Timer.periodic(
      const Duration(minutes: 3, seconds: 30),
      (_) async {
        if (_webTurnRefreshInFlight ||
            attempt != _startAttempt ||
            !_clientRunning ||
            _state == ConnectState.disconnected ||
            _state == ConnectState.disconnecting) {
          return;
        }
        _webTurnRefreshInFlight = true;
        try {
          await AndroidWebTurn.prepare(provider, force: true);
          if (attempt == _startAttempt && _clientRunning) {
            _log(S.mobLogWebTurnRefreshed(provider.toUpperCase()));
          }
        } catch (e) {
          if (attempt == _startAttempt && _clientRunning) {
            _log(S.mobLogWebTurnRefreshFailed(provider.toUpperCase(), e));
          }
        } finally {
          _webTurnRefreshInFlight = false;
        }
      },
    );
  }

  Future<void> prewarm() async {
    try {
      await _ensureRust();
    } catch (_) {}
  }

  Future<void> _ensureRust() {
    final existing = _rustInitFuture;
    if (existing != null) return existing;
    final future = _initRust();
    _rustInitFuture = future;
    return future.whenComplete(() {
      if (identical(_rustInitFuture, future) && !_rustReady) {
        _rustInitFuture = null;
      }
    });
  }

  Future<void> _initRust() async {
    try {
      await RustLib.init();
      _coreLogSub = rust.setupLogStream().listen(
        onCoreLine,
        onError: (Object error) => _log(S.logLogStreamError(error)),
        onDone: () => _log(S.logLogStreamClosed),
      );
      _rustReady = true;
      _log(S.logBridgeReady);
    } on Object catch (e) {
      throw Exception(_cleanError(e));
    }
  }

  Future<String?> toggle() async {
    final error = await (_state == ConnectState.disconnected
        ? start()
        : stop());
    if (error != null) _log('[CONNECT] $error');
    return error;
  }

  Future<String?> start() async {
    if (_state != ConnectState.disconnected) return null;

    LogService().clear();

    _lastError = null;
    _tunReady = false;
    // Поколение запуска: stop()/watchdog инкрементируют счётчик, и незрелый
    // _startInternal после каждого await понимает, что его отменили.
    final attempt = ++_startAttempt;
    _setState(ConnectState.connecting);
    _restartConnectWatchdog();

    try {
      final error = await _startInternal(attempt);
      if (error != null) {
        _setState(ConnectState.disconnected);
      }
      return error;
    } catch (e) {
      _setState(ConnectState.disconnected);
      final msg = S.errStartFailed(e);
      _log('[CONNECT] $msg');
      return msg;
    }
  }

  Future<String?> _startInternal(int attempt) async {
    await _ensureRust();
    if (attempt != _startAttempt) return null;

    final settings = await DbService.getSettings();
    final profile = await DbService.getActiveProfile(settings);
    if (profile == null) {
      return S.errNoProfile;
    }

    final ip = profile.ip?.trim() ?? '';
    final port = profile.port;
    final password = profile.password?.trim() ?? '';
    if (ip.isEmpty || !ImportService.isValidPort(port)) {
      return S.errProfileIncomplete(profile.name);
    }
    if (password.isEmpty) {
      return S.errNoPassword(profile.name);
    }

    if (Platform.isAndroid) {
      await AndroidVpn.requestNotifications();
      final granted = await AndroidVpn.prepare();
      if (!granted) {
        return S.errVpnPermissionDenied;
      }
      _ensureAndroidVpnEvents();
    }
    if (attempt != _startAttempt) return null;
    _activeSettings = settings;
    _lastServerNotice = null;
    _isPaused = false;
    _activeTunIp = null;
    _activeTunDns = null;

    var provider = settings.zzProvider.trim().toLowerCase();
    if (provider.isEmpty ||
        (!Platform.isAndroid && (provider == 'dion' || provider == 'max'))) {
      provider = 'vk_calls';
    }

    var hashMode = switch (settings.hashes) {
      'Авто ВК' => 'auto_js',
      'Авто API' => 'auto_api',
      _ => 'manual',
    };
    var authMode = switch (settings.workMode) {
      'Авто ВК' => 'auto_js',
      'Капча' => 'legacy',
      _ => 'vkcalls',
    };

    String? vkToken;
    var vkValue = '';
    var allowRedistribution = false;
    var maxTurnFile = '';
    var dionTurnFile = '';
    var coreProvider = 'vk_calls';

    if (provider == 'vk_workspace') {
      coreProvider = 'vk_workspace';
      hashMode = 'manual';
      vkValue = 'vk_teams';
    } else if (provider == 'dion' || provider == 'max') {
      coreProvider = provider;
      authMode = provider;
      hashMode = 'manual';
      try {
        final preparedPath = await AndroidWebTurn.prepare(provider);
        if (provider == 'max') {
          maxTurnFile = preparedPath;
        } else {
          dionTurnFile = preparedPath;
        }
      } catch (e) {
        return S.mobErrWebTurnPrepare(provider.toUpperCase(), e);
      }
    } else {
      if (authMode == 'auto_js' && hashMode != 'auto_js') {
        hashMode = 'auto_js';
      }

      if (hashMode == 'auto_api' ||
          hashMode == 'auto_js' ||
          authMode == 'auto_js') {
        final vk = await VkToken.readWithStatus();
        if (vk.issue != null) {
          return S.errVkTokenIssue(vk.issue!);
        }
        vkToken = vk.token;
        if (vkToken == null || vkToken.isEmpty) {
          return S.errVkLoginRequired;
        }
      }

      vkValue = settings.customHashes.trim();
      if (hashMode == 'manual' && vkValue.isEmpty) {
        return S.errManualHashesRequired;
      }

      VkAutoCallsManager? manager;
      if (hashMode == 'auto_api') {
        manager = VkAutoCallsManager();
        final workers = WorkerLimits.normalizeCount(profile.power);
        final batch = await manager.createForWorkers(
          token: vkToken!,
          workers: workers,
          onProgress: (created, total) =>
              _log(S.logCallCreated(created, total)),
        );
        if (batch == null) {
          manager.close();

          if (manager.tokenInvalidSeen) {
            await VkToken.delete();
            return S.errVkTokenInvalid;
          }
          return S.errVkCallsCreateFailed;
        }
        vkValue = batch.hashes.join(',');
        allowRedistribution = batch.needsWorkerRedistribution;
        _autoCallIds
          ..clear()
          ..addAll(batch.callIds);
        _autoApiToken = vkToken;
        _callsManager = manager;
      }
    }

    // Долгий await (создание звонков / подготовка TURN) мог быть отменён stop()/watchdog.
    if (attempt != _startAttempt) {
      await _finishAutoApiCalls();
      return null;
    }

    final turnTransport = settings.zzTurnTransport == 'tcp_tls'
        ? 'tcp_tls'
        : 'udp';
    final goobyEnabled = settings.zzGoobyEnabled && turnTransport == 'tcp_tls';
    final customTurnIps = settings.zzCustomTurnIps.trim().isNotEmpty
        ? settings.zzCustomTurnIps.trim()
        : TurnSubnetRegistry.getJoinedIpsForSubnet(settings.zzTurnSubnetId);

    final workers = provider == 'vk_calls'
        ? _workersForProfile(profile.power, hashMode, vkValue)
        : WorkerLimits.normalizeCount(profile.power);
    final config = rust.AppClientConfig(
      turn: '',
      customTurnIps: customTurnIps,
      port: '',
      listen: _listen,
      vk: vkValue,
      provider: coreProvider,
      vkHashMode: hashMode,
      peer: '$ip:$port',
      workers: BigInt.from(workers),
      allowHashRedistribution: allowRedistribution,
      deviceId: settings.deviceId,
      password: password,
      vkAuthMode: authMode,
      captchaMode: 'auto',

      fingerprint: settings.fingerprint.toLowerCase(),
      clientIds: _defaultClientIds,
      obfs: 'audio',
      turnTransport: turnTransport,
      gooby: goobyEnabled,
      goobyStrategy: settings.zzGoobyStrategy,
      maxTurnFile: maxTurnFile,
      dionTurnFile: dionTurnFile,
      diagnosticsEnabled: settings.zzDiagnosticsEnabled,
      generation: BigInt.from(_nextGeneration()),
      salt: _generateSalt(),

      tunUds: _tunMode,
      validateVkHashes: false,
      vkJsToken: vkToken ?? '',
      domainRouting: settings.zDomainRouting,
      excludeRuZones: settings.zExcludeRuZones,
      templateDomains: settings.zTemplateDomains,
      domainWhitelist: settings.zDomainWhitelist,
      directDomains: settings.zDirectDomains,
      ipRouting: settings.zIpRouting,
      ipWhitelist: settings.zIpWhitelist,
      directIps: settings.zDirectIps,
    );

    if (Platform.isAndroid) {
      await AndroidVpn.setBatterySaver(settings.zzBatterySaver);
    }

    // Последний барьер: без него stop() во время долгого await запустил бы
    // ядро, когда UI уже показал «Отключено».
    if (attempt != _startAttempt) {
      await _finishAutoApiCalls();
      return null;
    }

    _clientRunning = true;
    _traffic.beginSession(++_sessionId, DateTime.now().millisecondsSinceEpoch);
    if (provider == 'dion' || provider == 'max') {
      _startWebTurnRefresh(provider, attempt);
    } else {
      _stopWebTurnRefresh();
    }

    _coreRun = rust
        .startCsqttClient(config: config)
        .then((_) => _onCoreExited(null))
        .catchError(_onCoreExited);
    return null;
  }

  void _ensureAndroidVpnEvents() {
    if (_androidVpnSub != null) return;
    _androidVpnSub = AndroidVpn.events.listen((event) {
      if (event == 'ready') {
        _log(S.logVpnReady);
        _tunReady = true;
        if (_clientRunning &&
            _stats.activeWorkers > 0 &&
            _state != ConnectState.disconnecting) {
          _setState(ConnectState.connected);
        }
      } else if (event == 'revoked') {
        _log(S.logVpnRevoked);
        if (_state != ConnectState.disconnected) {
          unawaited(stop());
        }
      } else if (event.startsWith('error:')) {
        final msg = event.substring('error:'.length);
        _lastError = S.errVpnStartFailed(msg);
        _log('[VPN] ${_lastError!}');
        if (_state != ConnectState.disconnected) {
          unawaited(stop());
        }
      }
    });
  }

  Future<String?> stop() async {
    _stopWebTurnRefresh();
    if (Platform.isAndroid) {
      unawaited(AndroidVpn.stop());
      unawaited(AndroidWebTurn.closeDionConference());
    }
    if (_coreRun == null) {
      // Ядро ещё не запущено, но start() может висеть в ожидании (Авто API,
      // pkexec) — отменяем поколение запуска и возвращаем UI в исходное.
      if (_state == ConnectState.connecting) {
        _startAttempt++;
        _connectWatchdog?.cancel();
        _connectWatchdog = null;
        _setState(ConnectState.disconnected);
      }
      return null;
    }
    _setState(ConnectState.disconnecting);
    try {
      await rust.stopCsqttClient();
      return null;
    } catch (error) {
      _lastError = _cleanError(error);
      return _lastError;
    }
  }

  Future<void> waitForExit([
    Duration timeout = const Duration(seconds: 6),
  ]) async {
    final run = _coreRun;
    if (run == null) return;
    try {
      await run.timeout(timeout);
    } catch (_) {}
  }

  Future<void> _onCoreExited(Object? error) async {
    if (_coreRun == null) return;
    _coreRun = null;
    _clientRunning = false;
    _tunReady = false;
    _stats = const ConnectStats();
    _stopWebTurnRefresh();
    if (Platform.isAndroid) {
      unawaited(AndroidVpn.stop());
      unawaited(AndroidWebTurn.closeDionConference());
    }

    CaptchaService.abort(S.clientStoppedReason);

    if (error != null) {
      _lastError = _cleanError(error);
      _log('[CORE] ${_lastError!}');
    } else {
      _log(S.logCoreStopped);
    }

    await _finishAutoApiCalls();
    _setState(ConnectState.disconnected);
  }

  Future<void> _finishAutoApiCalls() async {
    final ids = List<String>.of(_autoCallIds);
    final token = _autoApiToken;
    final manager = _callsManager;
    _autoCallIds.clear();
    _autoApiToken = null;
    _callsManager = null;
    if (ids.isEmpty || token == null || manager == null) return;

    _log(S.logFinishingCalls(ids.length));
    await manager.finishAll(token, ids);
    manager.close();
  }

  void onCoreLine(String line) {
    _log(line);

    if (line.startsWith('CAPTCHA_SOLVE|')) {
      CaptchaService.handleSolveRequest(
        line,
        _log,
        clientRunning: _clientRunning,
      );
      return;
    }
    if (!line.startsWith(_eventPrefix)) return;
    final withoutPrefix = line.substring(_eventPrefix.length);
    final typeEnd = withoutPrefix.indexOf('|');
    if (typeEnd < 0) return;
    final type = withoutPrefix.substring(0, typeEnd);
    final payloadRaw = withoutPrefix.substring(typeEnd + 1);

    Map<String, dynamic> payload = {};
    if (payloadRaw.isNotEmpty && payloadRaw.startsWith('{')) {
      try {
        final decoded = jsonDecode(payloadRaw);
        if (decoded is Map<String, dynamic>) payload = decoded;
      } catch (_) {}
    }

    switch (type) {
      case 'STATS':
        final active = (payload['active'] as num?)?.toInt() ?? 0;
        final up = (payload['bytes_up'] as num?)?.toInt() ?? 0;
        final down = (payload['bytes_down'] as num?)?.toInt() ?? 0;
        _stats = ConnectStats(
          activeWorkers: active,
          bytesUp: up,
          bytesDown: down,
        );
        _traffic.sample(
          _sessionId,
          up,
          down,
          DateTime.now().millisecondsSinceEpoch,
        );

        if (active > 0 && _state == ConnectState.connecting) {
          _restartConnectWatchdog();
        }
        if (active > 0 &&
            _clientRunning &&
            _tunReady &&
            _state != ConnectState.disconnecting) {
          _setState(ConnectState.connected);
        }
        notifyListeners();

      case 'ACTIVE_ZERO':
        _stats = const ConnectStats();
        notifyListeners();

      case 'ERROR':
        final code = (payload['code'] as num?)?.toInt() ?? 0;
        final message = payload['message']?.toString() ?? '';
        final fatal = payload['fatal'] == true;
        _log(S.logCoreError(fatal, code, message));
        if (fatal) {
          _lastError = message.isEmpty ? S.errCoreGeneric : message;
          _clientRunning = false;
          _setState(ConnectState.disconnected);
        }
        notifyListeners();

      case 'STOPPED':
        _clientRunning = false;
        _stats = const ConnectStats();
        _setState(ConnectState.disconnected);

      case 'CONFIG':
        _restartConnectWatchdog();
        final configStr =
            payload['config']?.toString() ??
            (payloadRaw.startsWith('TUNCONF:') ? payloadRaw : '');
        if (configStr.startsWith('TUNCONF:')) {
          final conf = configStr.replaceFirst('TUNCONF:', '').trim();
          final parts = conf.split(':');
          final ip = parts.isNotEmpty ? parts[0] : '';
          final dns = parts.length > 1 ? parts[1] : '';
          _log(S.tunConfig(ip, dns));
          if (Platform.isAndroid) {
            final s = _activeSettings;
            _activeTunIp = ip;
            _activeTunDns = dns;
            final effectiveDns = resolveEffectiveTunDns(s?.zzVpnDns, dns);
            final isWhitelist = s?.zAppWhitelist ?? false;
            final rawApps = isWhitelist
                ? (s?.zWhitelistApps ?? '')
                : (s?.zExcludedApps ?? '');
            final appList = rawApps
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
            final directIps = (s?.zDirectIps ?? '')
                .split(RegExp(r'[,;\s\n\r]+'))
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
            unawaited(
              AndroidVpn.start(
                clientIp: ip,
                dns: effectiveDns,
                tunUds: AndroidVpn.tunUdsName,
                isWhitelist: isWhitelist,
                appList: appList,
                ipIsWhitelist: s?.zIpWhitelist ?? false,
                directIps: directIps,
              ),
            );
          } else {
            _tunReady = true;
            if (_clientRunning &&
                _stats.activeWorkers > 0 &&
                _state != ConnectState.disconnecting) {
              _setState(ConnectState.connected);
            }
          }
        }

      case 'SERVER_RESTART':
        _log(S.logServerRestart);

      case 'SERVER_NOTICE':
        final text = payload['text']?.toString().trim() ?? '';
        if (text.isNotEmpty) {
          _lastServerNotice = text;
          notifyListeners();
        }

      case 'TUN_LOST':
        if (_state != ConnectState.disconnected) {
          unawaited(stop());
        }

      case 'CALL_UNAVAILABLE':
        // Ядро дедуплицирует по хешу, поэтому каждая строка — новый дохлый хеш.
        // Сам хеш не выводим: это идентификатор звонка, не для логов.
        final code = (payload['code'] as num?)?.toInt() ?? 0;
        _log(S.callUnavailableLine(code));

      case 'READY':
      case 'STARTED':
        _restartConnectWatchdog();
      case 'PROGRESS':
      case 'PATH_HEALTH':
        break;
      case 'CAPTCHA_REQUEST':
        _connectWatchdog?.cancel();
        _connectWatchdog = null;
      case 'CAPTCHA_DONE':
        _restartConnectWatchdog();

      default:
        break;
    }
  }

  /// Число потоков, которое реально примет ядро: кратно 10, не больше 100.
  /// В ручном режиме число хешей больше не ограничивает максимум: ядро 2.5.0
  /// добавляет credential-когорты на тот же хеш.
  int _workersForProfile(int? requested, String hashMode, String vkValue) {
    var workers = WorkerLimits.normalizeCount(requested);
    if (hashMode != 'manual') return workers;

    final hashCount = vkValue
        .split(',')
        .where((hash) => hash.trim().isNotEmpty)
        .length;
    final maxByHashes = WorkerLimits.maxForHashes(hashCount);
    if (workers > maxByHashes) {
      _log(S.logWorkersCapped(workers, maxByHashes));
      workers = maxByHashes;
    }
    return workers;
  }

  int _lastGeneration = 0;

  /// Счётчик попыток запуска: растёт на каждый start() и на каждую отмену
  /// (stop()/watchdog), чтобы незрелый _startInternal прекращался сам.
  int _startAttempt = 0;

  int _nextGeneration() {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final generation = now > _lastGeneration ? now : _lastGeneration + 1;
    _lastGeneration = generation;
    return generation;
  }

  static String get _tunMode => AndroidVpn.tunUdsName;

  String _generateSalt() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();
  }

  static String _cleanError(Object error) {
    final text = error.toString();
    const markers = ['Stack backtrace:', '\nCaused by:'];
    var clean = text;
    for (final marker in markers) {
      final index = clean.indexOf(marker);
      if (index > 0) {
        clean = clean.substring(0, index).trim();
        break;
      }
    }
    return clean.isEmpty ? text : clean;
  }

  @override
  @protected
  void dispose() {
    _coreLogSub?.cancel();
    _androidVpnSub?.cancel();
    _connectWatchdog?.cancel();
    _callsManager?.close();
    super.dispose();
  }
}
