// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';

import 'package:flutter/material.dart';

import 'l10n/app_locale.dart';
import 'mobile/screen/mobile_root.dart';
import 'mobile/widgets/v2_tokens.dart';
import 'service/android_vpn.dart';
import 'service/app_visibility.dart';
import 'service/connect.dart';
import 'service/db.dart';
import 'service/deep_link.dart';
import 'service/deploy_service.dart';
import 'service/logs.dart';
import 'service/subscription_manager.dart';
import 'service/wifi_auto_pause.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  await Future.wait([
    LocaleService.init(),
    V2ThemeService.instance.init(),
    DbService.init(),
  ]);
  await Future.wait([DbService.getSettings(), DbService.getProfiles()]);
  final settings = DbService.cachedSettings!;
  LogService.setDeveloperMode(settings.zzDiagnosticsEnabled);
  AppVisibility.instance.setVisible(true);

  final navigatorKey = GlobalKey<NavigatorState>();
  runApp(CsqttrApp(navigatorKey: navigatorKey));

  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(SubscriptionManager.instance.init());
    unawaited(
      DeepLinkService.instance.start(navigatorKey, initialArguments: args),
    );
    unawaited(WifiAutoPauseService().init());
    unawaited(DeployService().init());
    unawaited(InstalledAppsCache.instance.initInBackground());
    unawaited(ConnectService().prewarm());
  });
}

class CsqttrApp extends StatelessWidget {
  const CsqttrApp({super.key, required this.navigatorKey});

  final GlobalKey<NavigatorState> navigatorKey;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: LocaleService.instance,
      builder: (context, _) {
        return ListenableBuilder(
          listenable: AppVisibility.instance.visible,
          builder: (context, _) => TickerMode(
            enabled: AppVisibility.instance.visible.value,
            child: MaterialApp(
              title: 'csqttr',
              navigatorKey: navigatorKey,
              debugShowCheckedModeBanner: false,
              scrollBehavior: const _V2SmoothScrollBehavior(),
              theme: ThemeData(
                useMaterial3: true,
                brightness: Brightness.dark,
                fontFamily: 'Nunito',
                scaffoldBackgroundColor: V2ColorScheme.dark.background,
                colorScheme: ColorScheme.fromSeed(
                  seedColor: Colors.grey,
                  brightness: Brightness.dark,
                  surface: V2ColorScheme.dark.bottomSurface,
                ),
              ),
              home: const MobileRoot(),
            ),
          ),
        );
      },
    );
  }
}

class _V2SmoothScrollBehavior extends MaterialScrollBehavior {
  const _V2SmoothScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}
