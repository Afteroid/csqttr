// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/service/app_routing_presets.dart';
import 'package:frontend/service/connect.dart';
import 'package:frontend/service/deploy_planner.dart';
import 'package:frontend/service/deploy_service.dart';
import 'package:frontend/service/diagnostic_parsers.dart';
import 'package:frontend/service/logs.dart';
import 'package:frontend/service/tunnel_traffic.dart';
import 'package:frontend/service/turn_subnets.dart';
import 'package:frontend/service/wifi_auto_pause.dart';

void main() {
  test('AppRoutingPresets сохраняет порядок выбора и дополняет пресетами', () {
    final ordered = AppRoutingPresets.orderedPackages(
      ['a', 'b', 'c', 'd'],
      ['c', 'a'],
    );
    expect(ordered, ['c', 'a', 'b', 'd']);

    final mergedDirect = AppRoutingPresets.merge(
      {'custom.app'},
      {'com.vkontakte.android', 'com.android.chrome', 'custom.app'},
      whitelist: false,
    );
    expect(mergedDirect, {'custom.app', 'com.vkontakte.android'});

    final mergedVpn = AppRoutingPresets.merge(
      {'custom.app'},
      {'com.vkontakte.android', 'com.android.chrome', 'custom.app'},
      whitelist: true,
    );
    expect(mergedVpn, {'custom.app', 'com.android.chrome'});
  });

  test('TurnSubnetRegistry содержит все подсети и алиасы', () {
    expect(TurnSubnetRegistry.subnets.length, 5);
    expect(
      TurnSubnetRegistry.getSubnet('91_231_132_0_22')?.id,
      '91_231_135_0_24',
    );
    expect(TurnSubnetRegistry.getIpsForSubnet('185_180_200_0_22'), [
      '185.180.202.14',
      '185.180.202.15',
    ]);
  });

  test('WifiAutoPause: нормализация SSID и режимы all/blacklist/whitelist', () {
    expect(normalizeWifiSsid('"HomeWiFi"'), 'HomeWiFi');
    expect(normalizeWifiSsid('<unknown ssid>'), isNull);
    expect(normalizeWifiSsid('bad\nssid'), isNull);

    final encoded = encodeWifiSsids(['Home', 'Office', 'Home']);
    expect(decodeWifiSsids(encoded), {'Home', 'Office'});

    expect(
      shouldPauseForWifiNetwork(
        enabled: true,
        wifiConnected: true,
        mode: WifiNetworkListMode.all,
        currentSsid: null,
        configuredSsids: const [],
      ),
      isTrue,
    );
    expect(
      shouldPauseForWifiNetwork(
        enabled: true,
        wifiConnected: true,
        mode: WifiNetworkListMode.whitelist,
        currentSsid: 'Home',
        configuredSsids: const ['Home'],
      ),
      isFalse,
    );
    expect(
      shouldPauseForWifiNetwork(
        enabled: true,
        wifiConnected: true,
        mode: WifiNetworkListMode.blacklist,
        currentSsid: 'Cafe',
        configuredSsids: const ['Cafe'],
      ),
      isTrue,
    );
    expect(
      shouldPauseForWifiNetwork(
        enabled: false,
        wifiConnected: true,
        mode: WifiNetworkListMode.all,
        currentSsid: 'Home',
        configuredSsids: const [],
      ),
      isFalse,
    );
  });

  test('TunnelTrafficTracker считает totals и скорость по STATS', () {
    final tracker = TunnelTrafficTracker();
    tracker.beginSession(1, 1000);
    tracker.sample(1, 1024, 2048, 2500);
    expect(tracker.state.sentBytes, 1024);
    expect(tracker.state.receivedBytes, 2048);
    expect(tracker.state.receiveBytesPerSecond, greaterThan(0));
    tracker.endSession(1);
    expect(tracker.state.receiveBytesPerSecond, 0.0);
    expect(tracker.state.sendBytesPerSecond, 0.0);
  });

  test(
    'StreamDiagnosticParser, TrafficDiagnosticParser и LogService парсят события ядра',
    () {
      final streamLine =
          '__CSQTT_STREAM__|{"worker":1,"attempt":2,"sequence":3,"time_ms":1700000000000,"elapsed_ms":42,"turn":"91.231.135.130:19302","transport":"TCP","stage":"dtls","status":"ok","reason":""}';
      expect(StreamDiagnosticParser.formatLine(streamLine), contains('#1'));

      final trafficLine =
          '__CSQTT_TRAFFIC__|{"sequence":1,"time_ms":1700000000000,"elapsed_ms":5000,"active":10,"app_up_bytes":5000,"app_down_bytes":10000,"counters":{"dispatch_bytes":5000,"no_worker_drops":0,"wrap_drops":0,"fragment_pool_drops":0,"udp_socket_bytes":6000,"udp_socket_packets":10,"udp_send_drops":0,"udp_closing_drops":0,"udp_would_block":0,"udp_wait_us":0,"udp_wait_max_us":0,"turn_enqueue_errors":0,"turn_queue_full":0,"turn_queue_wait_us":0,"turn_queue_wait_max_us":0,"turn_closing_drops":0,"relay_bytes":10000,"relay_packets":12,"relay_queue_drops":0,"relay_pool_drops":0,"auth_drops":0,"replay_drops":0,"non_rtp_drops":0,"non_ip_drops":0,"downlink_queue_drops":0,"tun_write_drops":0,"tun_would_block":0,"tun_transient_errors":0}}';
      expect(TrafficDiagnosticParser.formatLine(trafficLine), contains('10'));

      LogService().clear();
      LogService().add(
        '[GOOBY] TURN/TCP: разделение Allocate применено; стратегия=current',
      );
      expect(LogService().lines.last, contains('[GOOBY]'));
    },
  );

  test('DeployPlanner строит план установки/обновления и валидирует ключи', () {
    final cleanPlan = planDeploy(
      inventory: const ServerInventory(servers: [], busy: []),
      manualPorts: null,
      profilePeerPort: 46000,
      dockerInstall: false,
      appVersion: '2.5.3',
    );
    expect(cleanPlan.actions.length, 1);
    expect(cleanPlan.actions.first.kind, PlanKind.install);
    expect(cleanPlan.actions.first.peerPort, 46000);
    expect(cleanPlan.actions.first.webPort, 46002);

    final updatePlan = planDeploy(
      inventory: const ServerInventory(
        servers: [
          FoundServer(
            place: ServerPlace.standard,
            runtime: 'systemd',
            state: 'running',
            version: '2.5.0',
            peerPort: 46000,
            webPort: 46002,
            name: 'csqtt',
          ),
        ],
        busy: [],
      ),
      manualPorts: null,
      profilePeerPort: 46000,
      dockerInstall: false,
      appVersion: '2.5.3',
    );
    expect(updatePlan.actions.single.kind, PlanKind.update);

    final pwd = generate16CharPassword();
    expect(isValidTunnelPassword16(pwd), isTrue);
    expect(isValidTunnelPassword16('short'), isFalse);

    expect(validateSshPrivateKey('', ''), isNotNull);
    expect(validateSshPrivateKey('ssh-ed25519 AAAA...', ''), isNotNull);
    expect(
      validateSshPrivateKey(
        '-----BEGIN OPENSSH PRIVATE KEY-----\nabc\n-----END OPENSSH PRIVATE KEY-----',
        '',
      ),
      isNull,
    );
    expect(validateSshCertificate(''), isNull);
    expect(
      validateSshCertificate('ssh-ed25519-cert-v01@openssh.com AAAA'),
      isNull,
    );
  });

  test('Custom VPN DNS и webPanelEnabled сериализация работают корректно', () {
    expect(normalizeCustomVpnDnsList('1.1.1.1, 8.8.8.8'), '1.1.1.1,8.8.8.8');
    expect(normalizeCustomVpnDnsList('9.9.9.9'), '9.9.9.9');
    expect(normalizeCustomVpnDnsList('not-an-ip'), isNull);
    expect(normalizeCustomVpnDnsList('1.1.1.1, ::1'), isNull);
    expect(resolveEffectiveTunDns('default', '77.88.8.8'), '77.88.8.8');
    expect(
      resolveEffectiveTunDns('cloudflare', '77.88.8.8'),
      '1.1.1.1,1.0.0.1',
    );
    expect(resolveEffectiveTunDns('google', '77.88.8.8'), '8.8.8.8,8.8.4.4');
    expect(
      resolveEffectiveTunDns('quad9', '77.88.8.8'),
      '9.9.9.9,149.112.112.112',
    );
    expect(
      resolveEffectiveTunDns('custom:94.140.14.14, 94.140.15.15', '77.88.8.8'),
      '94.140.14.14,94.140.15.15',
    );
    expect(parseCustomVpnDnsIps('custom:1.2.3.4'), '1.2.3.4');

    final srv = DeployServerConfig(
      id: 's1',
      host: '1.2.3.4',
      webPanelEnabled: false,
    );
    final restored = DeployServerConfig.fromJson(srv.toJson());
    expect(restored.webPanelEnabled, isFalse);

    final legacy = DeployServerConfig.fromJson({'id': 's2', 'host': '5.6.7.8'});
    expect(legacy.webPanelEnabled, isTrue);
  });
}
