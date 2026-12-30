// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class InstalledAppInfo {
  const InstalledAppInfo({
    required this.name,
    required this.packageName,
    required this.isSystem,
    this.iconBytes,
  });

  final String name;
  final String packageName;
  final bool isSystem;
  final Uint8List? iconBytes;

  Map<String, dynamic> toJson() => {
    'name': name,
    'packageName': packageName,
    'isSystem': isSystem,
    if (iconBytes != null) 'iconB64': base64Encode(iconBytes!),
  };

  factory InstalledAppInfo.fromJson(Map<String, dynamic> json) {
    final b64 = json['iconB64']?.toString();
    Uint8List? icon;
    if (b64 != null && b64.isNotEmpty) {
      try {
        icon = base64Decode(b64);
      } catch (_) {}
    }
    return InstalledAppInfo(
      name: json['name']?.toString() ?? '',
      packageName: json['packageName']?.toString() ?? '',
      isSystem: json['isSystem'] == true,
      iconBytes: icon,
    );
  }
}

/// Кэш списка установленных приложений (память + диск) с периодической
/// фоновой проверкой новых/удалённых приложений.
class InstalledAppsCache extends ChangeNotifier {
  InstalledAppsCache._();

  static final InstalledAppsCache instance = InstalledAppsCache._();

  static const Duration _bgCheckInterval = Duration(minutes: 30);
  static const Duration _fullRefreshInterval = Duration(hours: 24);
  static const Duration _modalRecheckInterval = Duration(minutes: 3);

  List<InstalledAppInfo>? _apps;
  String? _signature;
  DateTime? _lastCheckedAt;
  DateTime? _lastFullRefreshAt;
  bool _diskLoaded = false;
  Future<List<InstalledAppInfo>>? _refreshFuture;
  Future<void>? _bgInitFuture;
  Timer? _periodicTimer;

  List<InstalledAppInfo> get cachedApps => _apps ?? const [];
  bool get hasCache => _apps != null && _apps!.isNotEmpty;

  Future<File?> _cacheFile() async {
    if (!Platform.isAndroid) return null;
    try {
      final dir = await getApplicationSupportDirectory();
      return File(
        '${dir.path}${Platform.pathSeparator}csqttr${Platform.pathSeparator}installed_apps_cache.json',
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _ensureDiskLoaded() async {
    if (_diskLoaded) return;
    _diskLoaded = true;
    final file = await _cacheFile();
    if (file == null || !await file.exists()) return;
    try {
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map) return;
      final listRaw = raw['apps'];
      if (listRaw is! List) return;
      final loaded = <InstalledAppInfo>[];
      for (final item in listRaw) {
        if (item is Map<String, dynamic>) {
          final app = InstalledAppInfo.fromJson(item);
          if (app.packageName.isNotEmpty) loaded.add(app);
        }
      }
      if (loaded.isNotEmpty && _apps == null) {
        _apps = List<InstalledAppInfo>.unmodifiable(loaded);
        _signature = raw['signature']?.toString();
        final checkedMs = (raw['checkedAtMs'] as num?)?.toInt();
        final fullMs = (raw['fullRefreshMs'] as num?)?.toInt();
        if (checkedMs != null && checkedMs > 0) {
          _lastCheckedAt = DateTime.fromMillisecondsSinceEpoch(checkedMs);
        }
        if (fullMs != null && fullMs > 0) {
          _lastFullRefreshAt = DateTime.fromMillisecondsSinceEpoch(fullMs);
        }
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> _saveToDisk() async {
    final file = await _cacheFile();
    final apps = _apps;
    if (file == null || apps == null) return;
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode({
          'signature': _signature ?? '',
          'checkedAtMs': _lastCheckedAt?.millisecondsSinceEpoch ?? 0,
          'fullRefreshMs': _lastFullRefreshAt?.millisecondsSinceEpoch ?? 0,
          'apps': apps.map((a) => a.toJson()).toList(),
        }),
        flush: true,
      );
    } catch (_) {}
  }

  /// Запускается после первого кадра при старте приложения: читает кэш с диска,
  /// иногда проверяет новые/удалённые приложения и обновляет кэш в фоне.
  Future<void> initInBackground() {
    if (!Platform.isAndroid) return Future<void>.value();
    return _bgInitFuture ??= _runBackgroundInit();
  }

  Future<void> _runBackgroundInit() async {
    await _ensureDiskLoaded();
    _periodicTimer ??= Timer.periodic(
      const Duration(hours: 2),
      (_) => unawaited(checkForUpdatesInBackground()),
    );
    // Даём холодному запуску спокойно отрисоваться и прогреть медиа.
    await Future<void>.delayed(const Duration(seconds: 2));
    await checkForUpdatesInBackground();
  }

  Future<void> checkForUpdatesInBackground({
    Duration minInterval = _bgCheckInterval,
  }) async {
    if (!Platform.isAndroid) return;
    await _ensureDiskLoaded();
    final now = DateTime.now();
    if (_apps == null || _apps!.isEmpty) {
      await refresh();
      return;
    }
    final lastCheck = _lastCheckedAt;
    if (lastCheck != null && now.difference(lastCheck) < minInterval) {
      return;
    }
    final lastFull = _lastFullRefreshAt;
    final needsFullByAge =
        lastFull == null || now.difference(lastFull) >= _fullRefreshInterval;
    if (needsFullByAge) {
      await refresh();
      return;
    }
    final currentSig = await AndroidVpn.getInstalledPackageSignature();
    _lastCheckedAt = now;
    if (currentSig != null &&
        currentSig.isNotEmpty &&
        currentSig != _signature) {
      await refresh(knownSignature: currentSig);
    } else {
      unawaited(_saveToDisk());
    }
  }

  Future<List<InstalledAppInfo>> ensureLoaded() async {
    if (!Platform.isAndroid) return const [];
    await _ensureDiskLoaded();
    if (_apps != null && _apps!.isNotEmpty) {
      unawaited(
        checkForUpdatesInBackground(minInterval: _modalRecheckInterval),
      );
      return _apps!;
    }
    return refresh();
  }

  Future<List<InstalledAppInfo>> refresh({String? knownSignature}) {
    if (!Platform.isAndroid) {
      return Future<List<InstalledAppInfo>>.value(const []);
    }
    final active = _refreshFuture;
    if (active != null) return active;

    final future = _performRefresh(knownSignature: knownSignature).whenComplete(
      () {
        _refreshFuture = null;
      },
    );
    _refreshFuture = future;
    return future;
  }

  Future<List<InstalledAppInfo>> _performRefresh({
    String? knownSignature,
  }) async {
    final apps = await AndroidVpn.getInstalledApps();
    final sig =
        knownSignature ?? await AndroidVpn.getInstalledPackageSignature();
    final now = DateTime.now();
    _apps = List<InstalledAppInfo>.unmodifiable(apps);
    if (sig != null && sig.isNotEmpty) {
      _signature = sig;
    }
    _lastCheckedAt = now;
    _lastFullRefreshAt = now;
    notifyListeners();
    unawaited(_saveToDisk());
    return _apps!;
  }
}

class AndroidVpn {
  AndroidVpn._();

  static const MethodChannel _vpnChannel = MethodChannel('csqttr/vpn');
  static const EventChannel _eventsChannel = EventChannel('csqttr/vpn_events');
  static const MethodChannel _appsChannel = MethodChannel('csqttr/apps');

  static const String tunUdsName = 'csqtt_tun_uds';

  static Stream<String>? _eventsStream;

  static Stream<String> get events => _eventsStream ??= _eventsChannel
      .receiveBroadcastStream()
      .map((event) => event?.toString() ?? '')
      .asBroadcastStream();

  static Future<bool> prepare() async {
    final granted = await _vpnChannel.invokeMethod<bool>('prepare');
    return granted == true;
  }

  static Future<void> requestNotifications() async {
    try {
      await _vpnChannel.invokeMethod<bool>('requestNotifications');
    } catch (_) {}
  }

  static Future<void> start({
    required String clientIp,
    required String dns,
    int mtu = 1300,
    String tunUds = tunUdsName,
    bool isWhitelist = false,
    List<String> appList = const [],
    bool ipIsWhitelist = false,
    List<String> directIps = const [],
  }) async {
    await _vpnChannel.invokeMethod<bool>('start', {
      'clientIp': clientIp,
      'dns': dns,
      'mtu': mtu,
      'tunUds': tunUds,
      'isWhitelist': isWhitelist,
      'appList': appList,
      'ipIsWhitelist': ipIsWhitelist,
      'directIps': directIps,
    });
  }

  static Future<void> reloadRouting({
    required String clientIp,
    required String dns,
    int mtu = 1300,
    String tunUds = tunUdsName,
    bool isWhitelist = false,
    List<String> appList = const [],
    bool ipIsWhitelist = false,
    List<String> directIps = const [],
  }) async {
    try {
      await _vpnChannel.invokeMethod<bool>('reloadRouting', {
        'clientIp': clientIp,
        'dns': dns,
        'mtu': mtu,
        'tunUds': tunUds,
        'isWhitelist': isWhitelist,
        'appList': appList,
        'ipIsWhitelist': ipIsWhitelist,
        'directIps': directIps,
      });
    } catch (_) {}
  }

  static Future<void> setBatterySaver(bool enabled) async {
    try {
      await _vpnChannel.invokeMethod<bool>('setBatterySaver', {
        'enabled': enabled,
      });
    } catch (_) {}
  }

  static Future<void> stop() async {
    try {
      await _vpnChannel.invokeMethod<bool>('stop');
    } catch (_) {}
  }

  static Future<bool> isRunning() async {
    try {
      return (await _vpnChannel.invokeMethod<bool>('isRunning')) == true;
    } catch (_) {
      return false;
    }
  }

  static Future<String?> getInstalledPackageSignature() async {
    try {
      return await _appsChannel.invokeMethod<String>(
        'getInstalledPackageSignature',
      );
    } catch (_) {
      return null;
    }
  }

  static Future<List<InstalledAppInfo>> getInstalledApps() async {
    final raw = await _appsChannel.invokeMethod<List<dynamic>>(
      'getInstalledApps',
    );
    if (raw == null) return const [];
    final apps = <InstalledAppInfo>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final pkg = item['packageName']?.toString() ?? '';
      if (pkg.isEmpty) continue;
      final icon = item['icon'];
      apps.add(
        InstalledAppInfo(
          name: item['name']?.toString() ?? pkg,
          packageName: pkg,
          isSystem: item['isSystem'] == true,
          iconBytes: icon is Uint8List ? icon : null,
        ),
      );
    }
    return apps;
  }
}

class AndroidWebTurn {
  AndroidWebTurn._();

  static const MethodChannel _channel = MethodChannel('csqttr/web_turn');

  static Future<bool> hasAccount(String provider) async {
    try {
      return (await _channel.invokeMethod<bool>('hasAccount', {
            'provider': provider,
          })) ==
          true;
    } catch (_) {
      return false;
    }
  }

  static Future<
    ({bool signedIn, String? groupId, String? displayName, String? avatarUrl})
  >
  getAccountInfo(String provider) async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'accountInfo',
        {'provider': provider},
      );
      if (raw == null) {
        return (
          signedIn: false,
          groupId: null,
          displayName: null,
          avatarUrl: null,
        );
      }
      final signedIn = raw['signedIn'] == true;
      final group = raw['groupId']?.toString();
      final display = raw['displayName']?.toString();
      final avatar = raw['avatarUrl']?.toString();
      return (
        signedIn: signedIn,
        groupId: group != null && group.isNotEmpty ? group : null,
        displayName: display != null && display.isNotEmpty ? display : null,
        avatarUrl: avatar != null && avatar.isNotEmpty ? avatar : null,
      );
    } catch (_) {
      return (
        signedIn: false,
        groupId: null,
        displayName: null,
        avatarUrl: null,
      );
    }
  }

  static Future<bool> login(String provider) async {
    final ok = await _channel.invokeMethod<bool>('login', {
      'provider': provider,
    });
    return ok == true;
  }

  static Future<void> removeAccount(String provider) async {
    try {
      await _channel.invokeMethod<bool>('removeAccount', {
        'provider': provider,
      });
    } catch (_) {}
  }

  static Future<String> prepare(String provider, {bool force = false}) async {
    final path = await _channel.invokeMethod<String>('prepare', {
      'provider': provider,
      'force': force,
    });
    if (path == null || path.isEmpty) {
      throw StateError('WebTurn prepare returned empty path for $provider');
    }
    return path;
  }

  static Future<bool> isDionConferenceActive() async {
    try {
      return (await _channel.invokeMethod<bool>('isDionConferenceActive')) ==
          true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> closeDionConference() async {
    try {
      await _channel.invokeMethod<bool>('closeDionConference');
    } catch (_) {}
  }
}

class WifiStateSnapshot {
  const WifiStateSnapshot({
    this.connected = false,
    this.ssid,
    this.hasLocationPermission = false,
    this.locationEnabled = false,
  });

  final bool connected;
  final String? ssid;
  final bool hasLocationPermission;
  final bool locationEnabled;

  factory WifiStateSnapshot.fromMap(Map<dynamic, dynamic> map) {
    final rawSsid = map['ssid']?.toString();
    return WifiStateSnapshot(
      connected: map['connected'] == true,
      ssid: rawSsid != null && rawSsid.isNotEmpty ? rawSsid : null,
      hasLocationPermission: map['hasLocationPermission'] == true,
      locationEnabled: map['locationEnabled'] == true,
    );
  }
}

class AndroidWifi {
  AndroidWifi._();

  static const MethodChannel _channel = MethodChannel('csqttr/wifi');
  static const EventChannel _eventsChannel = EventChannel('csqttr/wifi_events');

  static Stream<WifiStateSnapshot>? _eventsStream;

  static Stream<WifiStateSnapshot> get events =>
      _eventsStream ??= _eventsChannel
          .receiveBroadcastStream()
          .where((event) => event is Map)
          .map((event) => WifiStateSnapshot.fromMap(event as Map))
          .asBroadcastStream();

  static Future<WifiStateSnapshot> getState() async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getState',
      );
      if (raw == null) return const WifiStateSnapshot();
      return WifiStateSnapshot.fromMap(raw);
    } catch (_) {
      return const WifiStateSnapshot();
    }
  }

  static Future<List<String>> scanSsids() async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('scanSsids');
      return raw
              ?.map((e) => e.toString())
              .where((s) => s.isNotEmpty)
              .toList() ??
          const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<bool> requestLocationPermission() async {
    try {
      return (await _channel.invokeMethod<bool>('requestLocationPermission')) ==
          true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> startWatching() async {
    try {
      await _channel.invokeMethod<bool>('startWatching');
    } catch (_) {}
  }

  static Future<void> stopWatching() async {
    try {
      await _channel.invokeMethod<bool>('stopWatching');
    } catch (_) {}
  }
}

class AndroidResources {
  AndroidResources._();

  static const MethodChannel _channel = MethodChannel('csqttr/resources');

  static Future<Map<String, double>> sample({bool detailed = false}) async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>('sample', {
        'detailed': detailed,
      });
      if (raw == null) return const {};
      return raw.map(
        (key, value) =>
            MapEntry(key.toString(), value is num ? value.toDouble() : 0.0),
      );
    } catch (_) {
      return const {};
    }
  }
}
