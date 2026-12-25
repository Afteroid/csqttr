// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'android_vpn.dart';
import 'connect.dart';

@immutable
class MemoryBreakdown {
  const MemoryBreakdown({
    this.javaHeapMb = 0.0,
    this.nativeHeapMb = 0.0,
    this.graphicsMb = 0.0,
    this.codeMb = 0.0,
    this.stackMb = 0.0,
    this.privateOtherMb = 0.0,
    this.systemMb = 0.0,
    this.totalPssMb = 0.0,
  });

  final double javaHeapMb;
  final double nativeHeapMb;
  final double graphicsMb;
  final double codeMb;
  final double stackMb;
  final double privateOtherMb;
  final double systemMb;
  final double totalPssMb;
}

@immutable
class ResourceSnapshot {
  const ResourceSnapshot({
    this.cpuPercent = 0.0,
    this.ramMb = 0.0,
    this.rxSpeedKbps = 0.0,
    this.txSpeedKbps = 0.0,
    this.totalRxMb = 0.0,
    this.totalTxMb = 0.0,
    this.activeWorkers = 0,
    this.isTunnelRunning = false,
    this.breakdown = const MemoryBreakdown(),
  });

  final double cpuPercent;
  final double ramMb;
  final double rxSpeedKbps;
  final double txSpeedKbps;
  final double totalRxMb;
  final double totalTxMb;
  final int activeWorkers;
  final bool isTunnelRunning;
  final MemoryBreakdown breakdown;
}

class ResourceMonitorService extends ChangeNotifier {
  ResourceMonitorService._();

  static final ResourceMonitorService _instance = ResourceMonitorService._();
  factory ResourceMonitorService() => _instance;

  Timer? _timer;
  int _subscribers = 0;
  bool _detailedMemory = false;
  ResourceSnapshot _snapshot = const ResourceSnapshot();

  ResourceSnapshot get snapshot => _snapshot;

  void acquire({bool detailedMemory = false}) {
    _subscribers++;
    if (detailedMemory) _detailedMemory = true;
    if (_timer != null) return;
    unawaited(_tick());
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      unawaited(_tick());
    });
  }

  void release() {
    if (_subscribers > 0) _subscribers--;
    if (_subscribers == 0) {
      _timer?.cancel();
      _timer = null;
      _detailedMemory = false;
    }
  }

  Future<void> _tick() async {
    final connect = ConnectService();
    final traffic = connect.traffic;
    final activeWorkers = connect.stats.activeWorkers;
    final running =
        connect.state == ConnectState.connected ||
        connect.state == ConnectState.connecting;

    if (Platform.isAndroid) {
      final raw = await AndroidResources.sample(detailed: _detailedMemory);
      if (raw.isNotEmpty) {
        final totalPss = raw['ramMb'] ?? 0.0;
        _snapshot = ResourceSnapshot(
          cpuPercent: raw['cpuPercent'] ?? 0.0,
          ramMb: totalPss,
          rxSpeedKbps: traffic.receiveBytesPerSecond / 1024.0,
          txSpeedKbps: traffic.sendBytesPerSecond / 1024.0,
          totalRxMb: traffic.receivedBytes / (1024.0 * 1024.0),
          totalTxMb: traffic.sentBytes / (1024.0 * 1024.0),
          activeWorkers: activeWorkers,
          isTunnelRunning: running,
          breakdown: _detailedMemory
              ? MemoryBreakdown(
                  javaHeapMb: raw['javaHeapMb'] ?? 0.0,
                  nativeHeapMb: raw['nativeHeapMb'] ?? 0.0,
                  graphicsMb: raw['graphicsMb'] ?? 0.0,
                  codeMb: raw['codeMb'] ?? 0.0,
                  stackMb: raw['stackMb'] ?? 0.0,
                  privateOtherMb: raw['privateOtherMb'] ?? 0.0,
                  systemMb: raw['systemMb'] ?? 0.0,
                  totalPssMb: totalPss,
                )
              : MemoryBreakdown(totalPssMb: totalPss),
        );
        notifyListeners();
        return;
      }
    }

    final rssMb = ProcessInfo.currentRss / (1024.0 * 1024.0);
    _snapshot = ResourceSnapshot(
      cpuPercent: 0.0,
      ramMb: rssMb,
      rxSpeedKbps: traffic.receiveBytesPerSecond / 1024.0,
      txSpeedKbps: traffic.sendBytesPerSecond / 1024.0,
      totalRxMb: traffic.receivedBytes / (1024.0 * 1024.0),
      totalTxMb: traffic.sentBytes / (1024.0 * 1024.0),
      activeWorkers: activeWorkers,
      isTunnelRunning: running,
      breakdown: MemoryBreakdown(totalPssMb: rssMb),
    );
    notifyListeners();
  }
}
