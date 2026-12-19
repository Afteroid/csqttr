import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../lib/panel_peer.dart';

Future<void> main() async {
  final config = PanelPeerConfig(
    brokerHost: 'localhost',
    brokerPort: 14444,
    alias: 'my-panel',
    token: 'test-token-of-sufficient-length-test-only-0000',
  );
  for (final ip in [
    '127.0.0.1',
    '0.0.0.0',
    '10.0.0.1',
    '100.64.0.1',
    '169.254.169.254',
    '172.16.0.1',
    '192.168.0.1',
    '192.0.2.1',
    '198.18.0.1',
    '198.51.100.1',
    '203.0.113.1',
    '224.0.0.1',
    '::ffff:10.0.0.1',
    'example.org',
  ]) {
    try {
      PanelPeerVolunteer(config, panelIp: ip, panelPort: 443);
      throw StateError('Accepted forbidden address: $ip');
    } on FormatException {
      // Expected.
    }
  }

  final proxy = PanelPeerProxy(config, Uri.parse('https://panel.example:8443'));
  await proxy.start();
  try {
    final variants = [
      'CONNECT panel.example:443 HTTP/1.1',
      'CONNECT localhost:8443 HTTP/1.1',
      'CONNECT 169.254.169.254:8443 HTTP/1.1',
      'GET https://panel.example:8443/ HTTP/1.1',
    ];
    for (final first in variants) {
      final s = await Socket.connect(InternetAddress.loopbackIPv4, proxy.port);
      s.write('$first\r\n\r\n');
      final reply = await s
          .cast<List<int>>()
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 2));
      s.destroy();
      if (!reply.startsWith('HTTP/1.1 403 ')) {
        throw StateError('Did not reject $first');
      }
    }
  } finally {
    proxy.close();
  }
  await sslSmoke();
  print('PASS: nonpublic peer targets and out-of-scope CONNECTs blocked');
}

Future<void> sslSmoke() async {
  final temp = await Directory.systemTemp.createTemp('peer-smoke-');
  SecureServerSocket? server;
  PanelPeerProxy? proxy;
  PanelPeerVolunteer? peer;
  final accepted = <SecureSocket>[];
  try {
    final cert = '${temp.path}/certificate.pem';
    final key = '${temp.path}/key.pem';
    final result = await Process.run('openssl', [
      'req',
      '-x509',
      '-nodes',
      '-days',
      '1',
      '-newkey',
      'rsa:2048',
      '-keyout',
      key,
      '-out',
      cert,
      '-subj',
      '/CN=localhost',
      '-addext',
      'subjectAltName=DNS:localhost',
    ]);
    if (result.exitCode != 0) throw StateError('openssl failed');
    SecurityContext.defaultContext.setTrustedCertificates(cert);
    final tls = SecurityContext()
      ..useCertificateChain(cert)
      ..usePrivateKey(key);
    server = await SecureServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
      tls,
    );
    final config = PanelPeerConfig(
      brokerHost: 'localhost',
      brokerPort: server.port,
      alias: 'my-panel',
      token: 'test-token-of-sufficient-length-test-only-0000',
    );
    final volunteered = Completer<void>();
    final volunteerClosed = Completer<void>();
    server.listen((s) {
      accepted.add(s);
      var text = '';
      var role = '';
      s
          .cast<List<int>>()
          .transform(utf8.decoder)
          .listen(
            (data) {
              text += data;
              if (role.isEmpty && text.contains('\n')) {
                role = text.split(' ').first;
                if (role == 'owner') {
                  s.write('OK\nfixture-reply');
                } else if (role == 'peer') {
                  volunteered.complete();
                }
              }
              if (role == 'owner' && text.endsWith('fixture-request')) {
                s.write('forwarding-verified');
              }
            },
            onDone: () {
              if (role == 'peer') volunteerClosed.complete();
            },
          );
    });
    final url = Uri.parse('https://panel.example:8443');
    final offline = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final offlinePort = offline.port;
    await offline.close();
    proxy = PanelPeerProxy.pool([
      PanelPeerConfig(
        brokerHost: 'localhost',
        brokerPort: offlinePort,
        alias: config.alias,
        token: config.token,
      ),
      config,
    ], url);
    await proxy.start();
    final s = await Socket.connect(InternetAddress.loopbackIPv4, proxy.port);
    var received = '';
    final forward = Completer<void>();
    s.cast<List<int>>().transform(utf8.decoder).listen((data) {
      received += data;
      if (received.endsWith(
        'HTTP/1.1 200 Connection Established\r\n\r\nfixture-reply',
      )) {
        s.write('fixture-request');
      }
      if (received.endsWith('forwarding-verified')) forward.complete();
    });
    s.write(
      'CONNECT ${url.host}:${url.port} HTTP/1.1\r\nHost: ${url.authority}\r\n\r\n',
    );
    await forward.future.timeout(const Duration(seconds: 5));
    s.destroy();
    peer = PanelPeerVolunteer(config, panelIp: '1.1.1.1', panelPort: 443);
    peer.update(enabled: true, vpnRunning: false);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    if (volunteered.isCompleted) throw StateError('Registered without VPN');
    peer.update(enabled: true, vpnRunning: true);
    await volunteered.future.timeout(const Duration(seconds: 5));
    peer.update(enabled: true, vpnRunning: false);
    await volunteerClosed.future.timeout(const Duration(seconds: 5));
  } finally {
    proxy?.close();
    peer?.close();
    for (final s in accepted) {
      s.destroy();
    }
    await server?.close();
    await temp.delete(recursive: true);
  }
  print(
    'PASS: verified TLS broker, bidirectional bytes, VPN stop closes session',
  );
}
