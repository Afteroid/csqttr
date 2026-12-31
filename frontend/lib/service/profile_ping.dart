// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../l10n/app_locale.dart';
import '../../models/server_profile.dart';

sealed class ProfilePingResult {
  const ProfilePingResult();
}

final class ProfilePingOk extends ProfilePingResult {
  const ProfilePingOk(this.latencyMs);
  final int latencyMs;
}

final class ProfilePingFailure extends ProfilePingResult {
  const ProfilePingFailure(this.message);
  final String message;
}

class ProfilePingController extends ChangeNotifier {
  bool _running = false;
  int? _activeProfileId;
  bool _cancelled = false;
  final Map<int, ProfilePingResult> _results = {};

  bool get running => _running;
  int? get activeProfileId => _activeProfileId;
  ProfilePingResult? resultFor(int profileId) => _results[profileId];

  Future<void> pingAll(List<ServerProfile> profiles) async {
    if (_running || profiles.isEmpty) return;
    _running = true;
    _cancelled = false;
    notifyListeners();
    try {
      for (final profile in profiles) {
        if (_cancelled) break;
        _activeProfileId = profile.id;
        _results.remove(profile.id);
        notifyListeners();

        final result = await probeProfile(profile);
        if (_cancelled) break;
        _results[profile.id] = result;
        notifyListeners();
      }
    } finally {
      _running = false;
      _activeProfileId = null;
      _cancelled = false;
      notifyListeners();
    }
  }

  void cancel() {
    if (!_running) return;
    _cancelled = true;
    notifyListeners();
  }

  static Future<ProfilePingResult> probeProfile(
    ServerProfile profile, {
    Duration timeout = const Duration(milliseconds: 1200),
  }) async {
    final host = profile.ip?.trim() ?? '';
    final port = profile.port ?? 0;
    if (host.isEmpty || port <= 0 || port > 65535) {
      return ProfilePingFailure(S.mobTunnelPingFailed);
    }
    final sw = Stopwatch()..start();
    try {
      final addresses = await InternetAddress.lookup(host).timeout(timeout);
      if (addresses.isEmpty) {
        return ProfilePingFailure(S.mobTunnelPingFailed);
      }
      final addr = addresses.firstWhere(
        (a) => a.type == InternetAddressType.IPv4,
        orElse: () => addresses.first,
      );
      final socket = await RawDatagramSocket.bind(
        addr.type == InternetAddressType.IPv6
            ? InternetAddress.anyIPv6
            : InternetAddress.anyIPv4,
        0,
      );
      socket.close();
      return ProfilePingOk(sw.elapsedMilliseconds.clamp(1, 9999));
    } catch (_) {
      return ProfilePingFailure(S.mobTunnelPingFailed);
    }
  }
}
