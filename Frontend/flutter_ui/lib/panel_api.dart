import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

class PanelApiException implements Exception {
  const PanelApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Administration always uses the configured panel's origin. Credentials
/// and cookies are in-memory only, and redirects are never followed.
class PanelApi {
  PanelApi(
    Uri base, {
    HttpClient Function()? clientFactory,
    int? loopbackProxyPort,
    String? certificateFingerprint,
  }) : base = _validate(base),
       _client =
           clientFactory?.call() ??
           HttpClient(
             context: certificateFingerprint == null
                 ? null
                 : SecurityContext(withTrustedRoots: false),
           ) {
    if (certificateFingerprint != null) {
      final pin = certificateFingerprint
          .replaceAll(':', '')
          .trim()
          .toLowerCase();
      if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(pin) || clientFactory != null) {
        _client.close(force: true);
        throw const PanelApiException('Некорректный отпечаток SHA-256.');
      }
      // A manually verified leaf fingerprint identifies this exact endpoint,
      // including panels that ship a self-signed certificate. Pin mode does
      // not trust public roots in parallel and never accepts an unknown leaf.
      _client.badCertificateCallback = (cert, host, port) {
        final time = DateTime.now();
        return host == this.base.host &&
            port == this.base.port &&
            !time.isBefore(cert.startValidity) &&
            time.isBefore(cert.endValidity) &&
            sha256.convert(cert.der).toString() == pin;
      };
    }
    _client.connectionTimeout = const Duration(seconds: 8);
    if (loopbackProxyPort != null &&
        (loopbackProxyPort < 1 || loopbackProxyPort > 65535)) {
      _client.close(force: true);
      throw const PanelApiException('Некорректный порт P2P.');
    }
    _client.findProxy = (_) => loopbackProxyPort == null
        ? 'DIRECT'
        : 'PROXY 127.0.0.1:$loopbackProxyPort';
  }

  final Uri base;
  final HttpClient _client;
  String? _cookie;
  bool _closed = false;
  static const _timeout = Duration(seconds: 15);
  static const _maxResponse = 4 * 1024 * 1024;

  static Uri _validate(Uri uri) {
    if (uri.scheme != 'https' ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.authority.contains('@') ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.pathSegments.any(
          (s) => s == '.' || s == '..' || s.contains('/') || s.contains('\\'),
        )) {
      throw const PanelApiException(
        'Укажите HTTPS-адрес панели без логина, параметров и якоря.',
      );
    }
    return uri;
  }

  Uri _endpoint(List<String> segments) {
    if (segments.any((s) => s.isEmpty || s == '.' || s == '..')) {
      throw const PanelApiException('Некорректный идентификатор.');
    }
    final root = base.pathSegments.toList();
    while (root.isNotEmpty && root.last.isEmpty) {
      root.removeLast();
    }
    return base.replace(pathSegments: [...root, 'api', ...segments]);
  }

  static String _encodeCredential(String value) =>
      'c1:${base64.encode(utf8.encode(value).map((b) => (b + 47) & 255).toList())}';

  Future<_PanelResponse> _request(
    String method,
    List<String> segments, {
    Object? body,
    bool unauthenticated = false,
  }) async {
    if (_closed) throw const PanelApiException('Соединение с панелью закрыто.');
    final cookie = unauthenticated ? null : _cookie;
    if (!unauthenticated && cookie == null) {
      throw const PanelApiException('Войдите в панель.', statusCode: 401);
    }
    final uri = _endpoint(segments);
    HttpClientRequest? request;
    var timedOut = false;
    try {
      return await (() async {
        final outgoing = await _client.openUrl(method, uri);
        request = outgoing;
        if (timedOut) {
          outgoing.abort();
          throw TimeoutException('Panel request timed out');
        }
        outgoing.followRedirects = false;
        outgoing.headers.set(HttpHeaders.acceptHeader, 'application/json');
        if (cookie != null)
          outgoing.headers.set(HttpHeaders.cookieHeader, cookie);
        if (body != null) {
          final bytes = utf8.encode(jsonEncode(body));
          outgoing.headers.contentType = ContentType.json;
          outgoing.contentLength = bytes.length;
          outgoing.add(bytes);
        }
        final response = await outgoing.close();
        final code = response.statusCode;
        if (code < 200 || code >= 300) {
          if (code == 401 && _cookie == cookie) _cookie = null;
          final subscription = response.listen((_) {}, onError: (Object _) {});
          await subscription.cancel();
          throw PanelApiException(switch (code) {
            400 || 422 => 'Панель отклонила данные. Проверьте поля.',
            401 ||
            403 => 'Панель не приняла данные входа или сеанс закончился.',
            404 => 'Запись или API панели не найдены.',
            409 => 'Такая запись уже существует.',
            429 => 'Слишком много попыток. Подождите и повторите.',
            >= 300 && < 400 =>
              'Панель перенаправляет запрос. Проверьте её HTTPS-адрес.',
            _ => 'Ошибка панели (HTTP $code).',
          }, statusCode: code);
        }
        final bytes = BytesBuilder(copy: false);
        await for (final part in response) {
          if (bytes.length + part.length > _maxResponse) {
            throw const PanelApiException('Ответ панели слишком большой.');
          }
          bytes.add(part);
        }
        return _PanelResponse(
          bytes.takeBytes(),
          response.headers[HttpHeaders.setCookieHeader] ?? const [],
        );
      })().timeout(
        _timeout,
        onTimeout: () {
          timedOut = true;
          request?.abort();
          throw TimeoutException('Panel request timed out');
        },
      );
    } on PanelApiException {
      rethrow;
    } on HandshakeException {
      throw const PanelApiException(
        'Не удалось проверить TLS-сертификат панели.',
      );
    } on TimeoutException {
      throw const PanelApiException('Панель не ответила вовремя.');
    } catch (_) {
      throw const PanelApiException('Не удалось связаться с панелью.');
    }
  }

  Future<void> login(String user, String password) async {
    _cookie = null;
    final response = await _request(
      'POST',
      ['login'],
      unauthenticated: true,
      body: {
        'user': _encodeCredential(user),
        'pass': _encodeCredential(password),
      },
    );
    final pattern = RegExp(
      r'^([a-zA-Z0-9_-]+_session)=([a-zA-Z0-9_-]{16,128});',
    );
    for (final header in response.cookies) {
      final match = pattern.firstMatch(header);
      if (match != null) {
        _cookie = '${match.group(1)}=${match.group(2)}';
        return;
      }
    }
    throw const PanelApiException('Панель не выдала сеанс.');
  }

  Future<List<Map<String, dynamic>>> _list(String endpoint) async {
    final r = await _request('GET', [endpoint]);
    try {
      final body = jsonDecode(utf8.decode(r.bytes)) as List;
      return body
          .map((entry) => Map<String, dynamic>.from(entry as Map))
          .toList();
    } catch (_) {
      throw const PanelApiException('Панель вернула неподдерживаемый ответ.');
    }
  }

  Future<void> createClient(Map<String, dynamic> body) async {
    await _request('POST', ['clients'], body: body);
  }

  Future<void> updateClient(String password, Map<String, dynamic> body) async {
    await _request('POST', ['clients', password], body: body);
  }

  Future<void> deleteClient(String password) async {
    await _request('DELETE', ['clients', password]);
  }

  Future<void> toggleClient(String password) async {
    await _request('POST', ['clients', password, 'toggle']);
  }

  Future<void> extendClient(String password, int days) async {
    await _request(
      'POST',
      ['clients', password, 'extend'],
      body: {'days': days},
    );
  }

  Future<void> createGroup(String name) async {
    await _request('POST', ['groups'], body: {'name': name});
  }

  Future<void> updateGroup(String id, String name) async {
    await _request('PUT', ['groups', id], body: {'name': name});
  }

  Future<void> deleteGroup(String id) async {
    await _request('DELETE', ['groups', id]);
  }

  Future<List<Map<String, dynamic>>> clients() => _list('clients');
  Future<List<Map<String, dynamic>>> groups() => _list('groups');

  Future<void> logout() async {
    try {
      if (_cookie != null) await _request('POST', ['logout']);
    } finally {
      _cookie = null;
    }
  }

  void close() {
    _closed = true;
    _cookie = null;
    _client.close(force: true);
  }
}

class _PanelResponse {
  const _PanelResponse(this.bytes, this.cookies);
  final Uint8List bytes;
  final List<String> cookies;
}
