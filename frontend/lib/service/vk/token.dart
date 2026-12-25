// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../l10n/app_locale.dart';
import '../logs.dart';
import 'auth_url.dart';

class VkToken {
  VkToken._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _key = 'vk_eternal_token';
  static const MethodChannel _androidWebChannel = MethodChannel(
    'csqttr/webview',
  );

  static String? lastNotice;

  static String? fallbackDirForTest;

  static File get _fallbackFile {
    final base =
        fallbackDirForTest ??
        (Platform.isLinux
            ? (Platform.environment['XDG_DATA_HOME'] ??
                  '${Platform.environment['HOME']}/.local/share')
            : (Platform.environment['APPDATA'] ?? Directory.systemTemp.path));
    return File(
      '$base${Platform.pathSeparator}csqttr${Platform.pathSeparator}vk_token',
    );
  }

  static const String _authUrl =
      'https://oauth.vk.ru/authorize?'
      'client_id=7793118&'
      'scope=1073737727&'
      'redirect_uri=https://oauth.vk.ru/blank.html&'
      'display=page&'
      'response_type=token&'
      'revoke=1&'
      'v=5.199';

  static Future<String?> login() async {
    try {
      final rawUrl = await _androidWebChannel.invokeMethod<String>('vkAuth', {
        'url': _authUrl,
        'title': S.vkAuthWindowTitle,
      });
      if (rawUrl == null || rawUrl.isEmpty) {
        return S.vkWindowClosedEarly;
      }
      final capture = parseVkAuthUrl(rawUrl);
      if (capture != null && capture.hasToken) {
        return await save(capture.accessToken!);
      }
      if (capture != null && capture.hasError) {
        return S.vkOAuthError(capture.error!, capture.errorDescription ?? '');
      }
      if (capture != null && capture.hasCode) {
        return S.vkCodeInsteadOfToken;
      }
      return S.vkSilentTokenFailed;
    } catch (error) {
      return S.vkSaveFailedMsg(error);
    }
  }

  static Future<String?> save(String token) async {
    token = token.trim();

    final secureIssue = await _writeSecure(token);
    if (secureIssue == null) {
      LogService().add(S.vkTokenSaved);
      lastNotice = null;

      await _deleteFallback();
      return null;
    }

    try {
      final file = _fallbackFile;
      await file.parent.create(recursive: true);
      await file.writeAsString(token, flush: true);
      if (Platform.isLinux) {
        await Process.run('chmod', ['600', file.path]);
      }
      LogService().add(S.vkSecretFallback(secureIssue));
      lastNotice = S.vkFallbackNotice;
      return null;
    } catch (error) {
      LogService().add(S.vkTokenSaveFailed(error));
      lastNotice = null;
      return S.vkSaveFailedMsg(error);
    }
  }

  static Future<String?> _writeSecure(String token) async {
    try {
      await _storage.write(key: _key, value: token);
      return null;
    } catch (error) {
      return describeStorageError(error);
    }
  }

  static Future<({String? token, String? issue})> readWithStatus() async {
    String? secureIssue;
    try {
      final token = await _storage.read(key: _key);
      if (token != null && token.trim().isNotEmpty) {
        return (token: token.trim(), issue: null);
      }
    } catch (error) {
      secureIssue = describeStorageError(error);
    }

    try {
      final file = _fallbackFile;
      if (await file.exists()) {
        final token = (await file.readAsString()).trim();
        if (token.isEmpty) return (token: null, issue: secureIssue);

        if (await _writeSecure(token) == null) {
          await file.delete();
          LogService().add(S.vkTokenMoved);
        }
        return (token: token, issue: null);
      }
    } catch (_) {}
    return (token: null, issue: secureIssue);
  }

  static Future<String?> get() async => (await readWithStatus()).token;

  static Future<bool> has() async {
    final read = await readWithStatus();
    if (read.issue != null) {
      LogService().add(S.vkTokenUnavailable(read.issue!));
    }
    return read.token != null && read.token!.isNotEmpty;
  }

  static String? _cachedTokenTag;
  static ({String? displayName, String? avatarUrl})? _cachedProfile;

  static String _tokenTag(String token) {
    final prefix = token.length >= 12 ? token.substring(0, 12) : token;
    return '$prefix:${token.length}';
  }

  static File get _profileCacheFile => File(
    '${_fallbackFile.parent.path}${Platform.pathSeparator}vk_profile_cache.json',
  );

  static Future<({String? displayName, String? avatarUrl})>
  fetchProfileInfo() async {
    final token = await get();
    if (token == null || token.isEmpty) {
      _cachedTokenTag = null;
      _cachedProfile = null;
      return (displayName: null, avatarUrl: null);
    }
    final tag = _tokenTag(token);
    if (_cachedTokenTag == tag && _cachedProfile != null) {
      return _cachedProfile!;
    }
    try {
      final f = _profileCacheFile;
      if (await f.exists()) {
        final raw = jsonDecode(await f.readAsString());
        if (raw is Map && raw['tag'] == tag) {
          final info = (
            displayName: raw['displayName']?.toString(),
            avatarUrl: raw['avatarUrl']?.toString(),
          );
          if ((info.displayName ?? '').isNotEmpty) {
            _cachedTokenTag = tag;
            _cachedProfile = info;
            return info;
          }
        }
      }
    } catch (_) {}

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(
        Uri.parse(
          'https://api.vk.ru/method/users.get?fields=photo_200,screen_name&v=5.199',
        ),
      );
      req.headers.set('Authorization', 'Bearer $token');
      final resp = await req.close().timeout(const Duration(seconds: 6));
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is Map &&
          decoded['response'] is List &&
          (decoded['response'] as List).isNotEmpty) {
        final user = (decoded['response'] as List).first;
        if (user is Map) {
          final screen = user['screen_name']?.toString().trim() ?? '';
          final first = user['first_name']?.toString().trim() ?? '';
          final last = user['last_name']?.toString().trim() ?? '';
          final full = '$first $last'.trim();
          final display = screen.isNotEmpty
              ? '@$screen'
              : (full.isNotEmpty ? full : null);
          final avatar = user['photo_200']?.toString().trim();
          final info = (
            displayName: display,
            avatarUrl: avatar != null && avatar.isNotEmpty ? avatar : null,
          );
          _cachedTokenTag = tag;
          _cachedProfile = info;
          try {
            final f = _profileCacheFile;
            await f.parent.create(recursive: true);
            await f.writeAsString(
              jsonEncode({
                'tag': tag,
                'displayName': info.displayName,
                'avatarUrl': info.avatarUrl,
              }),
              flush: true,
            );
          } catch (_) {}
          return info;
        }
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }
    return (displayName: null, avatarUrl: null);
  }

  static String describeStorageError(Object error) {
    if (error is PlatformException) {
      switch (error.code) {
        case 'KeyringLocked':
          return S.vkKeyringLocked;
        case 'Libsecret error':
          return S.vkNoSecretService;
        case 'SecretNotFound':
          return S.vkSecretNotFound;
        default:
          return '${error.code}: ${error.message ?? S.vkNoDescription}';
      }
    }
    return error.toString();
  }

  static Future<void> _deleteFallback() async {
    try {
      final file = _fallbackFile;
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  static Future<bool> delete() async {
    _cachedTokenTag = null;
    _cachedProfile = null;
    try {
      final f = _profileCacheFile;
      if (await f.exists()) await f.delete();
    } catch (_) {}
    var ok = true;
    try {
      await _storage.delete(key: _key);
    } catch (error) {
      LogService().add(S.vkTokenDeleteFailed(describeStorageError(error)));
      ok = false;
    }
    try {
      await _deleteFallback();
    } catch (_) {
      ok = false;
    }
    if (Platform.isAndroid) {
      try {
        await _androidWebChannel.invokeMethod<bool>('clearCookies');
      } catch (_) {}
    }
    return ok;
  }
}
