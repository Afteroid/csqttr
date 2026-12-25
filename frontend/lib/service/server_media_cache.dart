// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'deploy_service.dart';

class ServerVideoEntry {
  const ServerVideoEntry({
    required this.textureId,
    required this.width,
    required this.height,
  });

  final int textureId;
  final double width;
  final double height;
}

/// Кэш нативных видео-текстур для обложек серверов.
/// Прогревает видео сразу при холодном запуске (старт первого кадра -> пауза),
/// чтобы на вкладке серверов не было видно "подгрузки".
class ServerMediaCache {
  ServerMediaCache._();

  static final ServerMediaCache instance = ServerMediaCache._();
  static const MethodChannel _channel = MethodChannel('csqttr/media');

  final Map<String, ServerVideoEntry> _entries = {};
  final Map<String, Future<ServerVideoEntry?>> _inFlight = {};
  final Map<String, int> _generations = {};

  ServerVideoEntry? getCached(String path) => _entries[path.trim()];

  void prewarmServers(Iterable<DeployServerConfig> servers) {
    if (!Platform.isAndroid) return;
    for (final s in servers) {
      final path = s.mediaPath.trim();
      if (s.mediaType == 'video' && path.isNotEmpty) {
        unawaited(ensurePrepared(path));
      }
    }
  }

  Future<ServerVideoEntry?> ensurePrepared(String rawPath) {
    final path = rawPath.trim();
    if (!Platform.isAndroid || path.isEmpty) {
      return Future<ServerVideoEntry?>.value(null);
    }
    final cached = _entries[path];
    if (cached != null) {
      return Future<ServerVideoEntry?>.value(cached);
    }
    final existing = _inFlight[path];
    if (existing != null) {
      return existing;
    }

    final gen = _generations[path] ?? 0;
    late final Future<ServerVideoEntry?> future;
    future = _prepare(path, gen).whenComplete(() {
      if (identical(_inFlight[path], future)) {
        _inFlight.remove(path);
      }
    });
    _inFlight[path] = future;
    return future;
  }

  Future<ServerVideoEntry?> _prepare(String path, int gen) async {
    try {
      if (!await File(path).exists()) return null;
      if ((_generations[path] ?? 0) != gen) return null;

      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'createVideoTexture',
        {'path': path, 'playing': false},
      );
      if (res == null) return null;
      final id = (res['textureId'] as num?)?.toInt();
      if (id == null) return null;

      if ((_generations[path] ?? 0) != gen) {
        unawaited(
          _channel.invokeMethod('disposeVideoTexture', {
            'textureId': id,
            'wasPlaying': false,
          }),
        );
        return null;
      }

      final w = ((res['width'] as num?)?.toDouble() ?? 1).clamp(1.0, 4096.0);
      final h = ((res['height'] as num?)?.toDouble() ?? 1).clamp(1.0, 4096.0);
      final entry = ServerVideoEntry(textureId: id, width: w, height: h);
      _entries[path] = entry;
      return entry;
    } catch (_) {
      return null;
    }
  }

  Future<void> setPlaying(int textureId, bool playing) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('setVideoPlaying', {
        'textureId': textureId,
        'delta': playing ? 1 : -1,
      });
    } catch (_) {}
  }

  Future<void> release(String rawPath) async {
    final path = rawPath.trim();
    if (!Platform.isAndroid || path.isEmpty) return;
    _generations[path] = (_generations[path] ?? 0) + 1;
    _inFlight.remove(path);
    final removed = _entries.remove(path);
    if (removed != null) {
      try {
        await _channel.invokeMethod('disposeVideoTexture', {
          'textureId': removed.textureId,
          'wasPlaying': false,
        });
      } catch (_) {}
    }
  }
}
