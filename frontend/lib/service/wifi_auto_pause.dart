// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../l10n/app_locale.dart';
import '../models/app_settings.dart';
import 'android_vpn.dart';
import 'connect.dart';
import 'db.dart';
import 'logs.dart';

enum WifiNetworkListMode {
  all('all'),
  blacklist('blacklist'),
  whitelist('whitelist');

  const WifiNetworkListMode(this.storedValue);
  final String storedValue;

  static WifiNetworkListMode fromStored(String? value) {
    return WifiNetworkListMode.values.firstWhere(
      (m) => m.storedValue == value,
      orElse: () => WifiNetworkListMode.all,
    );
  }
}

String? normalizeWifiSsid(String? raw) {
  final value = (raw ?? '').trim();
  if (value.isEmpty ||
      value.contains('\n') ||
      value.contains('\r') ||
      value.contains('\u0000')) {
    return null;
  }
  if (value.toLowerCase() == '<unknown ssid>') return null;
  final unquoted =
      value.length >= 2 && value.startsWith('"') && value.endsWith('"')
      ? value.substring(1, value.length - 1)
      : value;
  final trimmed = unquoted.trim();
  return trimmed.isEmpty ? null : trimmed;
}

Set<String> decodeWifiSsids(String? raw) {
  if (raw == null || raw.trim().isEmpty) return <String>{};
  final trimmed = raw.trim();
  if (trimmed.startsWith('[')) {
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is List) {
        return decoded
            .map((e) => normalizeWifiSsid(e?.toString()))
            .whereType<String>()
            .toSet();
      }
    } catch (_) {}
  }
  return trimmed
      .split(RegExp(r'[\n,;]+'))
      .map(normalizeWifiSsid)
      .whereType<String>()
      .toSet();
}

String encodeWifiSsids(Iterable<String> ssids) {
  final normalized =
      ssids.map(normalizeWifiSsid).whereType<String>().toSet().toList()..sort();
  return jsonEncode(normalized);
}

bool shouldPauseForWifiNetwork({
  required bool enabled,
  required bool wifiConnected,
  required WifiNetworkListMode mode,
  required String? currentSsid,
  required Iterable<String> configuredSsids,
}) {
  if (!enabled || !wifiConnected) return false;
  final ssid = normalizeWifiSsid(currentSsid);
  final configured = configuredSsids
      .map(normalizeWifiSsid)
      .whereType<String>()
      .toSet();
  final listed = ssid != null && configured.contains(ssid);
  return switch (mode) {
    WifiNetworkListMode.all => true,
    WifiNetworkListMode.whitelist => !listed,
    WifiNetworkListMode.blacklist => listed,
  };
}

class WifiAutoPauseService extends ChangeNotifier {
  WifiAutoPauseService._();

  static final WifiAutoPauseService _instance = WifiAutoPauseService._();
  factory WifiAutoPauseService() => _instance;

  StreamSubscription<WifiStateSnapshot>? _wifiSub;
  StreamSubscription<AppSettings?>? _settingsSub;
  bool _started = false;
  bool _pausedByWifi = false;
  WifiStateSnapshot _wifi = const WifiStateSnapshot();
  AppSettings? _settings;

  bool get pausedByWifi => _pausedByWifi;
  WifiStateSnapshot get wifiState => _wifi;
  String? get currentSsid => _wifi.ssid;

  Future<void> init() async {
    if (_started || !Platform.isAndroid) return;
    _started = true;
    _settings = DbService.cachedSettings ?? await DbService.getSettings();
    _settingsSub = DbService.watchSettings().listen((s) {
      _settings = s;
      _syncWatching();
      _evaluate();
    });
    _wifiSub = AndroidWifi.events.listen((snap) {
      _wifi = snap;
      _rememberDiscoveredSsid(snap.ssid);
      _evaluate();
      notifyListeners();
    });
    _syncWatching();
    _wifi = await AndroidWifi.getState();
    _evaluate();
  }

  void _syncWatching() {
    if (!Platform.isAndroid) return;
    if (_settings?.zzWifiAutoPause == true) {
      AndroidWifi.startWatching();
    } else {
      AndroidWifi.stopWatching();
    }
  }

  Future<void> _rememberDiscoveredSsid(String? rawSsid) async {
    final s = _settings;
    if (s == null || !s.zzWifiAutoPause) return;
    final ssid = normalizeWifiSsid(rawSsid);
    if (ssid == null) return;
    final saved = decodeWifiSsids(s.zzWifiSavedSsids);
    if (saved.contains(ssid)) return;
    await DbService.updateSettings((cur) {
      final updated = {...decodeWifiSsids(cur.zzWifiSavedSsids), ssid};
      return cur..zzWifiSavedSsids = encodeWifiSsids(updated);
    });
  }

  @override
  void dispose() {
    _wifiSub?.cancel();
    _wifiSub = null;
    _settingsSub?.cancel();
    _settingsSub = null;
    super.dispose();
  }

  void _evaluate() {
    final s = _settings;
    if (s == null) return;
    final shouldPause = shouldPauseForWifiNetwork(
      enabled: s.zzWifiAutoPause,
      wifiConnected: _wifi.connected,
      mode: WifiNetworkListMode.fromStored(s.zzWifiMode),
      currentSsid: _wifi.ssid,
      configuredSsids: decodeWifiSsids(s.zzWifiSelectedSsids),
    );
    final connect = ConnectService();
    final tunnelActive =
        connect.state == ConnectState.connected ||
        connect.state == ConnectState.connecting;
    final effectivePause = tunnelActive && shouldPause;
    if (effectivePause == _pausedByWifi) return;
    _pausedByWifi = effectivePause;
    if (tunnelActive) {
      connect.setPaused(effectivePause);
      LogService().add(
        effectivePause ? S.mobWifiPausedLog : S.mobWifiResumedLog,
      );
    }
    notifyListeners();
  }

  void onTunnelConnected() {
    _pausedByWifi = false;
    _evaluate();
  }

  void onTunnelStopped() {
    if (_pausedByWifi) {
      _pausedByWifi = false;
      notifyListeners();
    }
  }
}
