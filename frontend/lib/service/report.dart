// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../models/server_profile.dart';
import '../l10n/app_locale.dart';
import 'connect.dart';
import 'db.dart';
import 'logs.dart';

class ReportService {
  ReportService._();

  static const int _logTailLines = 30;

  static Future<String> generateReport() async {
    final packageInfo = await PackageInfo.fromPlatform();
    final connect = ConnectService();
    final profiles = await DbService.getProfiles();
    final activeId = await DbService.getActiveProfileId();
    final active = activeId == null
        ? null
        : profiles.where((p) => p.id == activeId).firstOrNull;

    final StringBuffer sb = StringBuffer();
    sb.writeln('=== csqttr Diagnostic Report ===');
    sb.writeln(
      'App Version: ${packageInfo.version}+${packageInfo.buildNumber}',
    );
    sb.writeln('OS: ${Platform.operatingSystem} ${_cleanOsVersion()}');
    sb.writeln('Locale: ${Platform.localeName}');
    sb.writeln('Processors: ${Platform.numberOfProcessors}');

    sb.writeln('---');
    sb.writeln(S.reportConnectionSection);
    sb.writeln(S.reportStateLine(connect.state.name));
    final stats = connect.stats;
    sb.writeln(
      S.reportStreamsLine(
        stats.activeWorkers,
        _formatBytes(stats.bytesUp),
        _formatBytes(stats.bytesDown),
      ),
    );
    if (connect.lastError != null) {
      sb.writeln(S.reportLastErrorLine(connect.lastError!));
    }

    sb.writeln('---');
    sb.writeln(S.reportProfilesLine(profiles.length));
    if (active != null) {
      sb.writeln(_describeProfile(active, isActive: true));
      sb.writeln(S.reportActiveFirst);
    }
    for (final profile in profiles) {
      if (profile.id == active?.id) continue;
      sb.writeln(_describeProfile(profile));
    }

    final logs = LogService().lines;
    if (logs.isNotEmpty) {
      sb.writeln('---');
      sb.writeln(S.reportLogTail(_logTailLines));
      final tail = logs.length > _logTailLines
          ? logs.sublist(logs.length - _logTailLines)
          : logs;
      for (final line in tail) {
        sb.writeln('| $line');
      }
    }

    return sb.toString();
  }

  static String _describeProfile(
    ServerProfile profile, {
    bool isActive = false,
  }) {
    return S.reportProfile(
      profile.name ?? S.unnamedProfile,
      profile.ip ?? '?',
      '${profile.port ?? "?"}',
      '${profile.power ?? "?"}',
      isActive,
    );
  }

  static Future<bool> copyToClipboard() async {
    try {
      final report = await generateReport();
      await Clipboard.setData(ClipboardData(text: report));
      return true;
    } catch (_) {
      return false;
    }
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes ${S.unitB}';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} ${S.unitKB}';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} ${S.unitMB}';
    }
    return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} ${S.unitGB}';
  }

  static String _cleanOsVersion() => Platform.operatingSystemVersion;
}
