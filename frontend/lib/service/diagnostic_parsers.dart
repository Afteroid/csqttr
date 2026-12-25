// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:convert';

import '../l10n/app_locale.dart';

class StreamDiagnosticParser {
  StreamDiagnosticParser._();

  static const String prefix = '__CSQTT_STREAM__|';

  static String? formatLine(String line) {
    if (!line.startsWith(prefix) || line.length > 4096) return null;
    try {
      final decoded = jsonDecode(line.substring(prefix.length));
      if (decoded is! Map<String, dynamic>) return null;
      final worker = decoded['worker'];
      final attempt = decoded['attempt'];
      final timeMs = decoded['time_ms'];
      final elapsedMs = decoded['elapsed_ms'];
      final turn = decoded['turn']?.toString() ?? '';
      final transport = decoded['transport']?.toString() ?? '';
      final stage = decoded['stage']?.toString() ?? '';
      final status = decoded['status']?.toString() ?? '';
      if (worker is! int ||
          attempt is! int ||
          timeMs is! int ||
          elapsedMs is! int ||
          turn.isEmpty ||
          stage.isEmpty ||
          status.isEmpty) {
        return null;
      }
      final reason = (decoded['reason']?.toString() ?? '').trim();
      final dt = DateTime.fromMillisecondsSinceEpoch(timeMs).toLocal();
      final stamp =
          '${dt.hour.toString().padLeft(2, '0')}:'
          '${dt.minute.toString().padLeft(2, '0')}:'
          '${dt.second.toString().padLeft(2, '0')}.'
          '${dt.millisecond.toString().padLeft(3, '0')}';
      return S.mobStreamDiagFormat(
        worker,
        stamp,
        attempt,
        turn,
        transport,
        stage,
        status,
        elapsedMs,
        reason.length > 512 ? reason.substring(0, 512) : reason,
      );
    } catch (_) {
      return null;
    }
  }
}

class TrafficDiagnosticParser {
  TrafficDiagnosticParser._();

  static const String prefix = '__CSQTT_TRAFFIC__|';

  static String? formatLine(String line) {
    if (!line.startsWith(prefix) || line.length > 8192) return null;
    try {
      final decoded = jsonDecode(line.substring(prefix.length));
      if (decoded is! Map<String, dynamic>) return null;
      final timeMs = decoded['time_ms'];
      final ms = decoded['elapsed_ms'];
      final active = decoded['active'];
      final appUp = decoded['app_up_bytes'];
      final appDown = decoded['app_down_bytes'];
      final c = decoded['counters'];
      if (timeMs is! int ||
          ms is! int ||
          ms <= 0 ||
          active is! int ||
          appUp is! int ||
          appDown is! int ||
          c is! Map<String, dynamic>) {
        return null;
      }
      int n(String key) {
        final v = c[key];
        return v is int && v >= 0 ? v : 0;
      }

      String rate(int bytes) => (bytes * 8.0 / ms / 1000.0).toStringAsFixed(2);

      final dt = DateTime.fromMillisecondsSinceEpoch(timeMs).toLocal();
      final stamp =
          '${dt.hour.toString().padLeft(2, '0')}:'
          '${dt.minute.toString().padLeft(2, '0')}:'
          '${dt.second.toString().padLeft(2, '0')}';

      return S.mobTrafficDiagFormat(
        stamp: stamp,
        ms: ms,
        active: active,
        upMbps: rate(appUp),
        downMbps: rate(appDown),
        dispatchBytes: n('dispatch_bytes'),
        udpSocketBytes: n('udp_socket_bytes'),
        udpSocketPackets: n('udp_socket_packets'),
        relayBytes: n('relay_bytes'),
        relayPackets: n('relay_packets'),
        turnQueueFull: n('turn_queue_full'),
        turnQueueWaitUs: n('turn_queue_wait_us'),
        udpWouldBlock: n('udp_would_block'),
        udpWaitUs: n('udp_wait_us'),
        turnQueueWaitMaxUs: n('turn_queue_wait_max_us'),
        udpWaitMaxUs: n('udp_wait_max_us'),
        noWorkerDrops: n('no_worker_drops'),
        wrapDrops: n('wrap_drops'),
        fragmentPoolDrops: n('fragment_pool_drops'),
        turnEnqueueErrors: n('turn_enqueue_errors'),
        udpSendDrops: n('udp_send_drops'),
        udpClosingDrops: n('udp_closing_drops'),
        turnClosingDrops: n('turn_closing_drops'),
        relayQueueDrops: n('relay_queue_drops'),
        relayPoolDrops: n('relay_pool_drops'),
        authDrops: n('auth_drops'),
        replayDrops: n('replay_drops'),
        nonRtpDrops: n('non_rtp_drops'),
        nonIpDrops: n('non_ip_drops'),
        downlinkQueueDrops: n('downlink_queue_drops'),
        tunWriteDrops: n('tun_write_drops'),
        tunWouldBlock: n('tun_would_block'),
        tunTransientErrors: n('tun_transient_errors'),
      );
    } catch (_) {
      return null;
    }
  }
}
