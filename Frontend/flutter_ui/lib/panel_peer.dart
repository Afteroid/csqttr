import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const _connectTimeout = Duration(seconds: 8);
const _sessionLimit = Duration(seconds: 120);
final _aliasFormat = RegExp(r'^[a-z0-9][a-z0-9_-]{0,62}$');
final _tokenFormat = RegExp(r'^[A-Za-z0-9_-]{43,128}$');

class PanelPeerConfig {
  PanelPeerConfig({
    required this.brokerHost,
    required this.brokerPort,
    required this.alias,
    required this.token,
    this.certificate,
  }) {
    if (brokerHost.isEmpty ||
        brokerHost.length > 253 ||
        !RegExp(r'^[A-Za-z0-9.:_-]+$').hasMatch(brokerHost) ||
        brokerPort < 1 ||
        brokerPort > 65535 ||
        !_aliasFormat.hasMatch(alias) ||
        !_tokenFormat.hasMatch(token)) {
      throw const FormatException('Некорректные данные P2P-координатора.');
    }
  }

  final String brokerHost;
  final int brokerPort;
  final String alias;
  final String token;
  final String? certificate;

  // Default trust roots and broker hostname verification are required.
  Future<SecureSocket> _connect() {
    final pem = certificate;
    final trust = pem == null
        ? null
        : (SecurityContext(withTrustedRoots: false)
            ..setTrustedCertificatesBytes(utf8.encode(pem)));
    return SecureSocket.connect(
      brokerHost,
      brokerPort,
      context: trust,
      timeout: _connectTimeout,
    );
  }

  Future<void> _introduce(Socket socket, String role) async {
    socket.add(ascii.encode('$role $alias $token\n'));
    await socket.flush().timeout(_connectTimeout);
  }
}

// A socket's stream has one listener. Retain bytes coalesced with the
// handshake when advancing from the line protocol to forwarding TLS.
class _Reader {
  _Reader(Socket socket) : _chunks = StreamIterator(socket);
  final StreamIterator<Uint8List> _chunks;
  Uint8List? _buffer;
  int _offset = 0;

  Future<bool> _next() async {
    if (_buffer != null && _offset < _buffer!.length) return true;
    if (!await _chunks.moveNext()) return false;
    _buffer = _chunks.current;
    _offset = 0;
    return true;
  }

  Future<String> line(int limit) async {
    final bytes = <int>[];
    while (await _next()) {
      while (_offset < _buffer!.length) {
        final c = _buffer![_offset++];
        if (c == 10) return ascii.decode(bytes);
        if (bytes.length == limit || c > 127) {
          throw const FormatException('Invalid relay handshake');
        }
        bytes.add(c);
      }
    }
    throw const FormatException('Incomplete relay handshake');
  }

  Future<void> forward(Socket target) async {
    while (await _next()) {
      if (_offset < _buffer!.length) {
        target.add(Uint8List.sublistView(_buffer!, _offset));
        _offset = _buffer!.length;
        await target.flush();
      }
    }
  }

  Future<void> close() => _chunks.cancel();
}

Future<void> _pipe(_Reader a, Socket toA, _Reader b, Socket toB) async {
  await Future.any([a.forward(toB), b.forward(toA)]).timeout(_sessionLimit);
}

/// A local transport adapter, not an HTTP reverse proxy. Dart's HttpClient
/// establishes the actual HTTPS session with the panel, not the peer or broker.
class PanelPeerProxy {
  PanelPeerProxy(PanelPeerConfig config, Uri panel)
    : this.pool([config], panel);

  PanelPeerProxy.pool(this.configs, Uri panel)
    : _authority = _panelAuthority(panel);

  final List<PanelPeerConfig> configs;
  final String _authority;
  ServerSocket? _server;
  bool _closed = false;
  final _sockets = <Socket>{};
  int _sessions = 0;
  int get port => _server?.port ?? (throw StateError('P2P proxy not active'));

  static String _panelAuthority(Uri uri) {
    if (uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.authority.contains('@') ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.port < 1 ||
        uri.port > 65535) {
      throw const FormatException('Укажите HTTPS-адрес панели.');
    }
    final host = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
    return '$host:${uri.port}';
  }

  Future<void> start() async {
    if (_closed || _server != null) throw StateError('Proxy cannot be started');
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    if (_closed || _server != null) {
      await server.close();
      throw StateError('Proxy cannot be started');
    }
    _server = server;
    server.listen((socket) {
      if (_closed || _sessions >= 4) {
        socket.destroy();
        return;
      }
      _sessions++;
      _sockets.add(socket);
      unawaited(_serve(socket));
    }, onError: (Object _) => close());
  }

  Future<void> _serve(Socket local) async {
    final input = _Reader(local);
    Socket? remote;
    _Reader? response;
    var acknowledged = false;
    try {
      final first = await input.line(1024).timeout(_connectTimeout);
      final allowed =
          first == 'CONNECT $_authority HTTP/1.1\r' ||
          first == 'CONNECT $_authority HTTP/1.0\r';
      if (!allowed) {
        local.write('HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n');
        await local.flush().timeout(_connectTimeout);
        return;
      }
      await (() async {
        var remaining = 8192;
        while (remaining > 0) {
          final h = await input.line(1024);
          remaining -= h.length + 1;
          if (h == '\r') return;
        }
        throw const FormatException('Oversized CONNECT header');
      })().timeout(_connectTimeout);
      (remote, response) = await _availableRelay();
      if (_closed) return;
      acknowledged = true;
      local.write('HTTP/1.1 200 Connection Established\r\n\r\n');
      await local.flush().timeout(_connectTimeout);
      await _pipe(input, local, response, remote);
    } catch (_) {
      if (!acknowledged && !_closed) {
        try {
          local.write('HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n');
          await local.flush().timeout(_connectTimeout);
        } catch (_) {}
      }
    } finally {
      _sockets.remove(local);
      _sockets.remove(remote);
      local.destroy();
      remote?.destroy();
      unawaited(input.close());
      if (response != null) unawaited(response.close());
      _sessions--;
    }
  }

  Future<(Socket, _Reader)> _availableRelay() async {
    if (configs.isEmpty) throw const FormatException('No relay configured');
    final winner = Completer<(Socket, _Reader)>();
    final waiting = <Socket>{};
    var remaining = configs.length;
    for (final config in configs) {
      unawaited(() async {
        Socket? socket;
        _Reader? reader;
        var won = false;
        try {
          socket = await config._connect();
          if (_closed || winner.isCompleted) return;
          waiting.add(socket);
          _sockets.add(socket);
          reader = _Reader(socket);
          await config._introduce(socket, 'owner');
          if (await reader.line(128).timeout(_connectTimeout) != 'OK' ||
              _closed ||
              winner.isCompleted)
            return;
          won = true;
          waiting.remove(socket);
          winner.complete((socket, reader));
          for (final other in waiting) {
            other.destroy();
          }
        } catch (_) {
          // Other entries remain eligible until one peer is ready.
        } finally {
          if (!won) {
            waiting.remove(socket);
            _sockets.remove(socket);
            socket?.destroy();
            if (reader != null) unawaited(reader.close());
          }
          if (--remaining == 0 && !winner.isCompleted) {
            winner.completeError(const FormatException('No relay available'));
          }
        }
      }());
    }
    return winner.future;
  }

  void close() {
    _closed = true;
    unawaited(_server?.close());
    _server = null;
    for (final socket in _sockets.toList()) {
      socket.destroy();
    }
    _sockets.clear();
  }
}

/// Explicit, one-panel opt-in. The coordinator cannot nominate destinations.
/// Never resolve the panel address on behalf of a remote requester.
class PanelPeerVolunteer {
  PanelPeerVolunteer(
    this.config, {
    required String panelIp,
    required this.panelPort,
  }) : _panel = _publicIpv4(panelIp) {
    if (panelPort < 1 || panelPort > 65535) {
      throw const FormatException('Некорректный HTTPS-порт панели.');
    }
  }

  final PanelPeerConfig config;
  final InternetAddress _panel;
  final int panelPort;
  final _sockets = <Socket>{};
  int _generation = 0;
  bool _running = false;
  bool _closed = false;
  Timer? _retry;

  static InternetAddress _publicIpv4(String host) {
    final a = InternetAddress.tryParse(host);
    if (a == null || a.type != InternetAddressType.IPv4 || host != a.address) {
      throw const FormatException('Укажите публичный IPv4 панели.');
    }
    final [x, y, z, _] = a.rawAddress.toList();
    if (x == 0 ||
        x == 10 ||
        x == 127 ||
        x >= 224 ||
        (x == 100 && y >= 64 && y <= 127) ||
        (x == 169 && y == 254) ||
        (x == 172 && y >= 16 && y <= 31) ||
        (x == 192 && (y == 0 || y == 168 || (y == 88 && z == 99))) ||
        (x == 198 && (y == 18 || y == 19 || (y == 51 && z == 100))) ||
        (x == 203 && y == 0 && z == 113)) {
      throw const FormatException('Нужен глобально маршрутизируемый IPv4.');
    }
    return a;
  }

  void update({required bool enabled, required bool vpnRunning}) {
    final active = !_closed && enabled && vpnRunning;
    if (active == _running) return;
    _running = active;
    _generation++;
    _retry?.cancel();
    _retry = null;
    for (final socket in _sockets.toList()) {
      socket.destroy();
    }
    _sockets.clear();
    if (active) unawaited(_serve(_generation));
  }

  bool _active(int id) => _running && id == _generation;

  Future<void> _serve(int id) async {
    Socket? broker;
    Socket? upstream;
    _Reader? request;
    _Reader? reply;
    var retry = const Duration(seconds: 4);
    try {
      broker = await config._connect();
      if (!_active(id)) return;
      _sockets.add(broker);
      request = _Reader(broker);
      await config._introduce(broker, 'peer');
      if (await request.line(128).timeout(const Duration(minutes: 2)) != 'OK' ||
          !_active(id))
        return;
      try {
        upstream = await Socket.connect(
          _panel,
          panelPort,
          timeout: _connectTimeout,
        );
      } catch (_) {
        if (_active(id)) {
          broker.write('REJECTED\n');
          await broker.flush().timeout(_connectTimeout);
        }
        return;
      }
      if (!_active(id)) return;
      _sockets.add(upstream);
      reply = _Reader(upstream);
      broker.write('OK\n');
      await broker.flush().timeout(_connectTimeout);
      retry = const Duration(milliseconds: 350);
      await _pipe(request, broker, reply, upstream);
    } catch (_) {
      // Retry with a bounded delay, without logging credentials or destinations.
    } finally {
      _sockets.remove(broker);
      _sockets.remove(upstream);
      broker?.destroy();
      upstream?.destroy();
      if (request != null) unawaited(request.close());
      if (reply != null) unawaited(reply.close());
      if (_active(id)) _retry = Timer(retry, () => unawaited(_serve(id)));
    }
  }

  void close() {
    _closed = true;
    update(enabled: false, vpnRunning: false);
  }
}
