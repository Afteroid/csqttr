// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';

import 'package:flutter/services.dart';

import '../l10n/app_locale.dart';
import '../src/rust/api/simple.dart';

class CaptchaService {
  CaptchaService._();

  static bool _busy = false;

  static Duration _timeoutFor(String mode) {
    switch (mode) {
      case 'selected':
        return const Duration(seconds: 120);
      case 'manual':
        return const Duration(seconds: 60);
      default:
        return const Duration(seconds: 40);
    }
  }

  static void handleSolveRequest(
    String line,
    void Function(String message) log, {
    required bool clientRunning,
  }) {
    final parts = line.split('|');
    if (parts.length < 4) {
      log(S.captchaBadRequest(line));
      return;
    }
    if (!clientRunning) {
      log(S.captchaClientStoppedLog);
      return;
    }
    if (_busy) {
      log(S.captchaAlreadyOpenLog);
      submitCaptchaResult(result: 'error:busy');
      return;
    }
    final mode = parts[1];
    final redirectUri = parts[2];
    _busy = true;
    _solve(mode, redirectUri, log).whenComplete(() {
      _busy = false;
    });
  }

  static void abort(String reason) {
    // На Android окно капчи закрывается само при остановке ядра/таймауте.
  }

  static const MethodChannel _androidWebChannel = MethodChannel(
    'csqttr/webview',
  );

  static Future<void> _solve(
    String mode,
    String redirectUri,
    void Function(String message) log,
  ) async {
    final timeout = _timeoutFor(mode);
    log(S.captchaOpeningLog(mode, timeout.inSeconds));

    try {
      final res = await _androidWebChannel
          .invokeMethod<String>('solveCaptcha', {
            'url': redirectUri,
            'title': S.captchaWindowTitle,
            'timeoutSec': timeout.inSeconds,
          });
      final payload = (res == null || res.isEmpty) ? 'error:closed' : res;
      final reason = payload.startsWith('error:')
          ? S.captchaReasonClosed
          : S.captchaReasonCaptured;
      final delivered = await submitCaptchaResult(result: payload);
      log(
        delivered ? S.captchaAcceptedLog(reason) : S.captchaRejectedLog(reason),
      );
    } catch (error) {
      log(S.captchaOpenFailed(error));
      await submitCaptchaResult(result: 'error:webview');
    }
  }
}
