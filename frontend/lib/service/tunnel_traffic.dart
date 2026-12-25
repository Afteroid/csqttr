// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'package:flutter/foundation.dart';

import '../l10n/app_locale.dart';

@immutable
class TunnelTraffic {
  const TunnelTraffic({
    this.receivedBytes = 0,
    this.sentBytes = 0,
    this.receiveBytesPerSecond = 0.0,
    this.sendBytesPerSecond = 0.0,
    this.sampledAtMs,
  });

  final int receivedBytes;
  final int sentBytes;
  final double receiveBytesPerSecond;
  final double sendBytesPerSecond;
  final int? sampledAtMs;

  TunnelTraffic copyWith({
    int? receivedBytes,
    int? sentBytes,
    double? receiveBytesPerSecond,
    double? sendBytesPerSecond,
    int? sampledAtMs,
  }) {
    return TunnelTraffic(
      receivedBytes: receivedBytes ?? this.receivedBytes,
      sentBytes: sentBytes ?? this.sentBytes,
      receiveBytesPerSecond:
          receiveBytesPerSecond ?? this.receiveBytesPerSecond,
      sendBytesPerSecond: sendBytesPerSecond ?? this.sendBytesPerSecond,
      sampledAtMs: sampledAtMs ?? this.sampledAtMs,
    );
  }
}

/// Отслеживает суммарный трафик и скорость туннеля из событий `STATS`.
class TunnelTrafficTracker {
  TunnelTraffic _state = const TunnelTraffic();
  TunnelTraffic get state => _state;

  int? _generation;
  int _lastAtMs = 0;
  int _lastUp = 0;
  int _lastDown = 0;
  int _rateAtMs = 0;
  int _rateUp = 0;
  int _rateDown = 0;

  void reset() {
    _generation = null;
    _lastAtMs = 0;
    _lastUp = 0;
    _lastDown = 0;
    _rateAtMs = 0;
    _rateUp = 0;
    _rateDown = 0;
    _state = const TunnelTraffic();
  }

  void beginSession(int id, int nowMs) {
    _generation = id;
    _lastAtMs = nowMs;
    _lastUp = 0;
    _lastDown = 0;
    _rateAtMs = nowMs;
    _rateUp = 0;
    _rateDown = 0;
    _state = TunnelTraffic(
      receivedBytes: _state.receivedBytes,
      sentBytes: _state.sentBytes,
    );
  }

  void sample(int id, int bytesUp, int bytesDown, int nowMs) {
    if (_generation != id || nowMs <= _lastAtMs) return;
    final up = bytesUp < 0 ? 0 : bytesUp;
    final down = bytesDown < 0 ? 0 : bytesDown;
    final restarted = up < _lastUp || down < _lastDown;
    final addedUp = up < _lastUp ? up : up - _lastUp;
    final addedDown = down < _lastDown ? down : down - _lastDown;

    final updateRate = !restarted && nowMs - _rateAtMs >= 1000;
    final seconds = (nowMs - _rateAtMs) / 1000.0;
    _state = TunnelTraffic(
      receivedBytes: _state.receivedBytes + addedDown,
      sentBytes: _state.sentBytes + addedUp,
      receiveBytesPerSecond: restarted
          ? 0.0
          : (updateRate && seconds > 0
                ? (down - _rateDown) / seconds
                : _state.receiveBytesPerSecond),
      sendBytesPerSecond: restarted
          ? 0.0
          : (updateRate && seconds > 0
                ? (up - _rateUp) / seconds
                : _state.sendBytesPerSecond),
      sampledAtMs: nowMs,
    );
    _lastUp = up;
    _lastDown = down;
    _lastAtMs = nowMs;
    if (updateRate || restarted) {
      _rateAtMs = nowMs;
      _rateUp = up;
      _rateDown = down;
    }
  }

  void endSession(int? id) {
    if (id != null && id != _generation) return;
    _generation = null;
    _state = _state.copyWith(
      receiveBytesPerSecond: 0.0,
      sendBytesPerSecond: 0.0,
    );
  }

  static String formatAmount(double bytes) {
    var value = bytes < 0 ? 0.0 : bytes;
    final units = [
      S.mobTrafficUnitB,
      S.mobTrafficUnitKb,
      S.mobTrafficUnitMb,
      S.mobTrafficUnitGb,
      S.mobTrafficUnitTb,
    ];
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    if (unit == 0) {
      return '${value.toInt()} ${units[unit]}';
    }
    return '${value.toStringAsFixed(2)} ${units[unit]}';
  }

  static String formatSpeed(TunnelTraffic value) {
    if (value.sampledAtMs == null) return '↓ —   ↑ —';
    final perSec = S.mobTrafficPerSec;
    return '↓ ${formatAmount(value.receiveBytesPerSecond)}$perSec   ↑ ${formatAmount(value.sendBytesPerSecond)}$perSec';
  }

  static String formatTotal(TunnelTraffic value) {
    return S.mobTrafficTotal(
      formatAmount(value.receivedBytes.toDouble()),
      formatAmount(value.sentBytes.toDouble()),
    );
  }
}
