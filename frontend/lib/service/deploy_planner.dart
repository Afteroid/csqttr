// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:math';

import '../l10n/app_locale.dart';

class DeployDefaults {
  DeployDefaults._();

  static const int defaultSshPort = 22;
  static const int defaultPeerPort = 46000;
  static const int defaultWebPort = 46002;
  static const int defaultSidePeerPort = 46100;
  static const int defaultSideWebPort = 46102;
}

enum DeployInstance {
  main('main', DeployDefaults.defaultPeerPort, DeployDefaults.defaultWebPort),
  side(
    'side',
    DeployDefaults.defaultSidePeerPort,
    DeployDefaults.defaultSideWebPort,
  );

  const DeployInstance(this.wire, this.defaultPeerPort, this.defaultWebPort);
  final String wire;
  final int defaultPeerPort;
  final int defaultWebPort;
}

enum DeployActionMode {
  install('install'),
  update('update'),
  reinstall('reinstall');

  const DeployActionMode(this.wire);
  final String wire;
}

enum ServerPlace {
  standard('standard'),
  side('side'),
  panel('panel'),
  other('other'),
  leftover('leftover');

  const ServerPlace(this.wire);
  final String wire;

  static ServerPlace? tryParse(String? raw) {
    for (final p in values) {
      if (p.wire == raw) return p;
    }
    return null;
  }
}

class FoundServer {
  const FoundServer({
    required this.place,
    required this.runtime,
    required this.state,
    required this.version,
    required this.peerPort,
    required this.webPort,
    required this.name,
  });

  final ServerPlace place;
  final String runtime;
  final String state;
  final String? version;
  final int? peerPort;
  final int? webPort;
  final String name;

  bool get installed => state != 'leftover' && place != ServerPlace.leftover;

  DeployInstance get deployInstance =>
      place == ServerPlace.side ? DeployInstance.side : DeployInstance.main;

  int get peerPortOrDefault => peerPort ?? deployInstance.defaultPeerPort;

  factory FoundServer.fromMap(Map<dynamic, dynamic> map) {
    return FoundServer(
      place:
          ServerPlace.tryParse(map['place']?.toString()) ?? ServerPlace.other,
      runtime: map['runtime']?.toString() ?? '',
      state: map['state']?.toString() ?? '',
      version: map['version']?.toString(),
      peerPort: (map['peerPort'] as num?)?.toInt(),
      webPort: (map['webPort'] as num?)?.toInt(),
      name: map['name']?.toString() ?? '',
    );
  }
}

class BusyPort {
  const BusyPort({
    required this.proto,
    required this.port,
    required this.holder,
  });

  final String proto;
  final int port;
  final String holder;

  factory BusyPort.fromMap(Map<dynamic, dynamic> map) {
    return BusyPort(
      proto: map['proto']?.toString() ?? '',
      port: (map['port'] as num?)?.toInt() ?? 0,
      holder: map['holder']?.toString() ?? '',
    );
  }
}

class ServerInventory {
  const ServerInventory({required this.servers, required this.busy});

  final List<FoundServer> servers;
  final List<BusyPort> busy;

  factory ServerInventory.fromMap(Map<dynamic, dynamic> map) {
    final rawServers = map['servers'] as List<dynamic>? ?? const [];
    final rawBusy = map['busy'] as List<dynamic>? ?? const [];
    return ServerInventory(
      servers: rawServers
          .whereType<Map<dynamic, dynamic>>()
          .map(FoundServer.fromMap)
          .toList(),
      busy: rawBusy
          .whereType<Map<dynamic, dynamic>>()
          .map(BusyPort.fromMap)
          .where((b) => b.port > 0)
          .toList(),
    );
  }
}

enum PlanKind { install, update, installNextTo, replace }

class PlanAction {
  const PlanAction({
    required this.kind,
    required this.instance,
    required this.peerPort,
    required this.webPort,
    required this.title,
    required this.detail,
  });

  final PlanKind kind;
  final DeployInstance instance;
  final int peerPort;
  final int webPort;
  final String title;
  final String detail;

  bool get destructive => kind == PlanKind.replace;

  PlanAction copyWith({String? title, String? detail}) => PlanAction(
    kind: kind,
    instance: instance,
    peerPort: peerPort,
    webPort: webPort,
    title: title ?? this.title,
    detail: detail ?? this.detail,
  );
}

class DeployPlan {
  const DeployPlan({
    required this.servers,
    required this.actions,
    required this.notes,
  });

  final List<FoundServer> servers;
  final List<PlanAction> actions;
  final List<String> notes;

  DeployPlan copyWith({
    List<FoundServer>? servers,
    List<PlanAction>? actions,
    List<String>? notes,
  }) => DeployPlan(
    servers: servers ?? this.servers,
    actions: actions ?? this.actions,
    notes: notes ?? this.notes,
  );
}

class EffectiveServerPorts {
  const EffectiveServerPorts({
    required this.ssh,
    required this.peer,
    required this.web,
  });

  final int ssh;
  final int peer;
  final int web;
}

EffectiveServerPorts resolveServerPorts({
  required bool manualPorts,
  required String sshPort,
  required String peerPort,
  required String webPort,
}) {
  if (!manualPorts) {
    return const EffectiveServerPorts(
      ssh: DeployDefaults.defaultSshPort,
      peer: DeployDefaults.defaultPeerPort,
      web: DeployDefaults.defaultWebPort,
    );
  }
  int parseOr(String raw, int fallback) {
    final v = int.tryParse(raw.trim());
    return (v != null && v >= 1 && v <= 65535) ? v : fallback;
  }

  return EffectiveServerPorts(
    ssh: parseOr(sshPort, DeployDefaults.defaultSshPort),
    peer: parseOr(peerPort, DeployDefaults.defaultPeerPort),
    web: parseOr(webPort, DeployDefaults.defaultWebPort),
  );
}

bool isValidDeployPort(String value) {
  final v = int.tryParse(value.trim());
  return v != null && v >= 1 && v <= 65535;
}

bool isLine25(String? version) {
  if (version == null || version.isEmpty) return false;
  final parts = version.split('.');
  final major = int.tryParse(parts[0]);
  if (major == null) return false;
  final minor = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
  return major > 2 || (major == 2 && minor >= 5);
}

String comparableServerVersion(String raw) {
  final m = RegExp(r'\d+(?:\.\d+)*').firstMatch(raw.trim());
  return m?.group(0) ?? '';
}

bool isNewerServerVersion(String local, String remote) {
  final lp = comparableServerVersion(local)
      .split('.')
      .where((e) => e.isNotEmpty)
      .map((e) => int.tryParse(e) ?? 0)
      .toList();
  final rp = comparableServerVersion(remote)
      .split('.')
      .where((e) => e.isNotEmpty)
      .map((e) => int.tryParse(e) ?? 0)
      .toList();
  if (lp.isEmpty || rp.isEmpty) return false;
  final len = max(lp.length, rp.length);
  for (var i = 0; i < len; i++) {
    final a = i < lp.length ? lp[i] : 0;
    final b = i < rp.length ? rp[i] : 0;
    if (b != a) return b > a;
  }
  return false;
}

String sanitizeSshPassword(String value) =>
    value.replaceAll('\r', '').replaceAll('\n', '');

bool isValidTunnelPassword16(String password) =>
    password.length == 16 && RegExp(r'^[a-zA-Z0-9]{16}$').hasMatch(password);

bool isValidAlphaNumSecret(String value) =>
    value.isNotEmpty && RegExp(r'^[a-zA-Z0-9]+$').hasMatch(value);

String generate16CharPassword() {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';
  final rng = Random.secure();
  return List.generate(
    16,
    (_) => alphabet[rng.nextInt(alphabet.length)],
  ).join();
}

String generatePanelPassword([int length = 14]) {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';
  final rng = Random.secure();
  return List.generate(
    length,
    (_) => alphabet[rng.nextInt(alphabet.length)],
  ).join();
}

const List<String> _privateKeyHeaders = [
  'BEGIN OPENSSH PRIVATE KEY',
  'BEGIN RSA PRIVATE KEY',
  'BEGIN EC PRIVATE KEY',
  'BEGIN DSA PRIVATE KEY',
  'BEGIN PRIVATE KEY',
];

String? validateSshPrivateKey(String value, String passphrase) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return S.mobDeployKeyInvalid;
  final hasHeader = _privateKeyHeaders.any(trimmed.contains);
  if (trimmed.contains('BEGIN CERTIFICATE') && !hasHeader) {
    return S.mobDeployKeyX509;
  }
  if (trimmed.startsWith('ssh-') && !trimmed.contains('-----BEGIN')) {
    return S.mobDeployKeyPublicInserted;
  }
  if (!hasHeader) return S.mobDeployKeyInvalid;
  final looksEncrypted =
      trimmed.contains('ENCRYPTED') ||
      trimmed.contains('aes256-ctr') ||
      trimmed.contains('bcrypt');
  if (looksEncrypted && passphrase.trim().isEmpty) {
    return S.mobDeployKeyEncryptedNoPass;
  }
  return null;
}

String? validateSshCertificate(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.contains('BEGIN CERTIFICATE')) {
    return S.mobDeployKeyX509;
  }
  if (!trimmed.contains('-cert-') || !trimmed.contains('@openssh.com')) {
    return S.mobDeployCertInvalid;
  }
  return null;
}

String _runtimeLabel(String runtime) => switch (runtime) {
  'systemd' => S.mobDeployRuntimeSystemd,
  'docker' => S.mobDeployRuntimeDocker,
  'process' => S.mobDeployRuntimeProcess,
  _ => '',
};

(String title, String detail) describeFoundServer(
  FoundServer server,
  int? profilePeerPort,
) {
  if (server.place == ServerPlace.leftover || !server.installed) {
    final what = server.place == ServerPlace.leftover
        ? S.mobDeployStoppedService
        : S.mobDeployLeftoverInstall;
    return (what, server.name);
  }
  final title = 'csqttr ${server.version ?? S.mobDeployUnknownVerParen}';
  final parts = <String>[
    if (server.place == ServerPlace.side) S.mobDeploySideLabel,
    if (server.place == ServerPlace.panel) S.mobDeploySwgManagedLabel,
    if (server.place == ServerPlace.other) S.mobDeployOtherLabel(server.name),
    if (_runtimeLabel(server.runtime).isNotEmpty) _runtimeLabel(server.runtime),
    if (server.peerPort != null) S.mobDeployPortLabel(server.peerPort!),
    if (server.state == 'running') S.mobDeployStateRunning,
    if (server.state == 'stopped') S.mobDeployStateStopped,
    if (profilePeerPort != null &&
        server.peerPort == profilePeerPort &&
        (server.place == ServerPlace.standard ||
            server.place == ServerPlace.side))
      S.mobDeployProfileConnLabel,
  ];
  return (title, parts.join(', '));
}

DeployPlan planDeploy({
  required ServerInventory inventory,
  required ({int peer, int web})? manualPorts,
  required int? profilePeerPort,
  required bool dockerInstall,
  required String appVersion,
}) {
  final servers = inventory.servers;
  final notes = <String>[];
  if (servers.any((s) => s.place == ServerPlace.panel)) {
    notes.add(S.mobDeployPlanPanelManagedNote);
    return DeployPlan(servers: servers, actions: const [], notes: notes);
  }

  FoundServer? firstWhereOrNull(bool Function(FoundServer) test) {
    for (final s in servers) {
      if (test(s)) return s;
    }
    return null;
  }

  final standard = firstWhereOrNull((s) => s.place == ServerPlace.standard);
  final liveStandard = (standard != null && standard.installed)
      ? standard
      : null;
  final side = firstWhereOrNull(
    (s) => s.place == ServerPlace.side && s.installed,
  );
  final others = servers.where((s) => s.place == ServerPlace.other).toList();
  final leftovers = servers
      .where((s) => s.place == ServerPlace.leftover)
      .toList();

  for (final other in others) {
    notes.add(
      S.mobDeployOtherServerNote(
        other.name,
        other.peerPort,
        liveStandard != null,
      ),
    );
  }

  final wanted = dockerInstall ? 'docker' : 'systemd';
  String runtimeChange(FoundServer s) {
    if ((s.runtime == 'systemd' || s.runtime == 'docker') &&
        s.runtime != wanted) {
      return S.mobDeployRuntimeChangeNote(
        _runtimeLabel(s.runtime),
        _runtimeLabel(wanted),
      );
    }
    return '';
  }

  final removed = leftovers.isEmpty
      ? ''
      : S.mobDeployCleanupNote(leftovers.map((e) => e.name).join(', '));

  final taken = servers
      .where((s) => s.installed)
      .expand((s) => [s.peerPort, s.webPort])
      .whereType<int>()
      .toSet();

  String? clash(int peer, int web) {
    for (final b in inventory.busy) {
      if (b.port == peer || b.port == web) {
        return S.mobDeployPlanBusyPortNote(b.port, b.holder);
      }
    }
    if (taken.contains(peer) || taken.contains(web)) {
      return S.mobDeployPlanTakenPortNote(taken.contains(peer) ? peer : web);
    }
    return null;
  }

  final actions = <PlanAction>[];

  void addUpdate(FoundServer s, String title) {
    final main = s.place == ServerPlace.standard;
    final instance = main ? DeployInstance.main : DeployInstance.side;
    final pPort = s.peerPort ?? instance.defaultPeerPort;
    final wPort = s.webPort ?? instance.defaultWebPort;
    actions.add(
      PlanAction(
        kind: PlanKind.update,
        instance: instance,
        peerPort: pPort,
        webPort: wPort,
        title: title,
        detail: S.mobDeployUpdateDetail(
          s.version ?? '?',
          appVersion,
          pPort,
          '${runtimeChange(s)}${main ? removed : ""}',
        ),
      ),
    );
  }

  void addNew(
    PlanKind kind,
    DeployInstance instance,
    String title,
    String Function(int peer, int web) detail,
  ) {
    final mPeer = manualPorts?.peer;
    final mWeb = manualPorts?.web;
    final peer =
        (mPeer != null &&
            !(instance == DeployInstance.side && taken.contains(mPeer)))
        ? mPeer
        : instance.defaultPeerPort;
    final web =
        (mWeb != null &&
            !(instance == DeployInstance.side && taken.contains(mWeb)))
        ? mWeb
        : instance.defaultWebPort;
    final problem = clash(peer, web);
    if (problem != null) {
      notes.add(problem);
    } else {
      actions.add(
        PlanAction(
          kind: kind,
          instance: instance,
          peerPort: peer,
          webPort: web,
          title: title,
          detail: detail(peer, web),
        ),
      );
    }
  }

  final updates =
      <FoundServer>[
        if (liveStandard != null &&
            isLine25(liveStandard.version) &&
            others.isEmpty)
          liveStandard,
        ?side,
      ]..sort((a, b) {
        final aMatch = a.peerPort == profilePeerPort ? 0 : 1;
        final bMatch = b.peerPort == profilePeerPort ? 0 : 1;
        return aMatch.compareTo(bMatch);
      });

  for (final s in updates) {
    addUpdate(
      s,
      updates.length > 1
          ? S.mobDeployPlanUpdatePort(s.peerPort ?? s.peerPortOrDefault)
          : S.mobDeployBtnUpdate,
    );
  }

  if (liveStandard != null && !isLine25(liveStandard.version) && side == null) {
    final oldVer =
        'csqtt ${liveStandard.version ?? S.mobDeployUnknownVerParen}';
    addNew(
      PlanKind.installNextTo,
      DeployInstance.side,
      S.mobDeployPlanInstallNext,
      (peer, web) =>
          S.mobDeployInstallNextDetail(appVersion, peer, web, oldVer),
    );
    if (others.isEmpty) {
      actions.add(
        PlanAction(
          kind: PlanKind.replace,
          instance: DeployInstance.main,
          peerPort:
              liveStandard.peerPort ?? DeployInstance.main.defaultPeerPort,
          webPort: liveStandard.webPort ?? DeployInstance.main.defaultWebPort,
          title: S.mobDeployPlanReplace,
          detail: S.mobDeployReplaceDetail(
            oldVer,
            appVersion,
            '${runtimeChange(liveStandard)}$removed',
          ),
        ),
      );
    }
  } else if (liveStandard == null && side == null) {
    if (others.isEmpty) {
      addNew(
        PlanKind.install,
        DeployInstance.main,
        S.mobDeployPlanInstall,
        (peer, web) => S.mobDeployInstallMainDetail(
          appVersion,
          peer,
          web,
          standard != null,
          removed,
        ),
      );
    } else {
      addNew(
        PlanKind.install,
        DeployInstance.side,
        S.mobDeployPlanInstall,
        (peer, web) => S.mobDeployInstallSideDetail(appVersion, peer, web),
      );
    }
  }

  return DeployPlan(servers: servers, actions: actions, notes: notes);
}

List<FoundServer> removableServers(ServerInventory inventory) {
  final foreign = inventory.servers.any(
    (s) => s.place == ServerPlace.other || s.place == ServerPlace.panel,
  );
  return inventory.servers
      .where(
        (s) =>
            s.installed &&
            (s.place == ServerPlace.side ||
                (s.place == ServerPlace.standard && !foreign)),
      )
      .toList();
}

List<String> removalNotes(ServerInventory inventory) {
  final notes = <String>[];
  if (inventory.servers.any((s) => s.place == ServerPlace.panel)) {
    notes.add(S.mobDeployPlanPanelManagedNote);
  }
  final hasStandard = inventory.servers.any(
    (s) => s.place == ServerPlace.standard && s.installed,
  );
  final others = inventory.servers
      .where((s) => s.place == ServerPlace.other)
      .toList();
  if (hasStandard && others.isNotEmpty) {
    notes.add(
      S.mobDeployRemovalBlockedNote(others.map((e) => e.name).join(', ')),
    );
  }
  return notes;
}
