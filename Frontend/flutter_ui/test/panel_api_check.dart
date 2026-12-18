import 'dart:convert';
import 'dart:io';

import '../lib/panel_api.dart';

void check(bool valid) {
  if (!valid) throw StateError('Panel API mock check failed');
}

Future<void> main(List<String> args) async {
  final ssl = SecurityContext()
    ..useCertificateChain(args[0])
    ..usePrivateKey(args[1]);
  final server = await HttpServer.bindSecure(
    InternetAddress.loopbackIPv4,
    0,
    ssl,
  );
  var redirected = false;
  final requests = <String>[];
  server.listen((r) async {
    requests.add('${r.method} ${r.uri.path}');
    switch (r.uri.path) {
      case '/panel/api/login':
        final data = jsonDecode(await utf8.decoder.bind(r).join()) as Map;
        check(
          data['user'] ==
              'c1:${base64.encode(utf8.encode('юзер').map((b) => (b + 47) & 255).toList())}',
        );
        r.response.cookies.add(
          Cookie('csqtt_session', 'a1234567890123456789')..secure = true,
        );
      case '/other':
        redirected = true;
      default:
        check(
          r.headers.value(HttpHeaders.cookieHeader) ==
              'csqtt_session=a1234567890123456789',
        );
        if (r.method == 'GET' && r.uri.path.endsWith('groups')) {
          r.response.statusCode = 302;
          r.response.headers.set('location', '/other');
        } else if (r.method == 'GET') {
          r.response.write('[{"name":"test"}]');
        }
    }
    await r.response.close();
  });
  final url = Uri.parse('https://localhost:${server.port}/panel/');
  final trusted = SecurityContext()..setTrustedCertificates(args[0]);
  final api = PanelApi(url, clientFactory: () => HttpClient(context: trusted));
  final strictApi = PanelApi(url);
  final pinResult = Process.runSync('openssl', [
    'x509',
    '-in',
    args[0],
    '-noout',
    '-fingerprint',
    '-sha256',
  ]);
  check(pinResult.exitCode == 0);
  final pin = (pinResult.stdout as String).trim().split('=').last;
  final pinnedApi = PanelApi(url, certificateFingerprint: pin);
  final wrongPin = PanelApi(
    url,
    certificateFingerprint: List.filled(64, '0').join(),
  );
  try {
    try {
      await strictApi.login('юзер', 'pass');
      throw StateError('Untrusted TLS accepted!');
    } on PanelApiException catch (error) {
      check(error.statusCode == null && error.message.contains('TLS'));
    }
    try {
      await wrongPin.login('юзер', 'pass');
      throw StateError('Wrong pin accepted!');
    } on PanelApiException catch (error) {
      check(error.statusCode == null && error.message.contains('TLS'));
    }
    await pinnedApi.login('юзер', 'pass');
    check((await pinnedApi.clients()).single['name'] == 'test');
    await pinnedApi.logout();
    await api.login('юзер', 'pass');
    check((await api.clients()).single['name'] == 'test');
    await api.createClient({'name': 'config', 'days': 2});
    await api.updateClient('safe?value#x', {'name': 'renamed', 'days': 3});
    await api.toggleClient('config');
    await api.extendClient('config', 3);
    await api.deleteClient('config');
    await api.createGroup('group');
    await api.updateGroup('id', 'new');
    await api.deleteGroup('id');
    try {
      await api.groups();
      throw StateError('Redirect accepted!');
    } on PanelApiException catch (error) {
      check(error.statusCode == 302);
    }
    check(!redirected);
    check(requests.contains('PUT /panel/api/groups/id'));
    check(requests.contains('POST /panel/api/clients/safe%3Fvalue%23x'));
    await api.logout();
    print('Panel API HTTPS mock passed');
  } finally {
    api.close();
    strictApi.close();
    pinnedApi.close();
    wrongPin.close();
    await server.close(force: true);
  }
}
