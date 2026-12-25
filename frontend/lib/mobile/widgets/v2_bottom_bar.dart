// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'package:flutter/material.dart';

import '../../l10n/app_locale.dart';
import 'v2_icons.dart';
import 'v2_tokens.dart';

enum MobileTab { connection, logs, deploy, routing }

class V2BottomBar extends StatelessWidget {
  const V2BottomBar({
    super.key,
    required this.selected,
    required this.onSelect,
  });

  final MobileTab selected;
  final ValueChanged<MobileTab> onSelect;

  static String _svgFor(MobileTab tab) {
    switch (tab) {
      case MobileTab.connection:
        return V2Icons.house;
      case MobileTab.logs:
        return V2Icons.terminal;
      case MobileTab.deploy:
        return V2Icons.cloud;
      case MobileTab.routing:
        return V2Icons.routing;
    }
  }

  static String _labelFor(MobileTab tab) {
    switch (tab) {
      case MobileTab.connection:
        return S.mobTabConnection;
      case MobileTab.logs:
        return S.mobTabLogs;
      case MobileTab.deploy:
        return S.mobTabDeploy;
      case MobileTab.routing:
        return S.mobTabRouting;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    const tabs = MobileTab.values;
    final selectedIndex = tabs.indexOf(selected).clamp(0, tabs.length - 1);

    return RepaintBoundary(
      child: Container(
        height: V2Sizes.bottomBarHeight,
        decoration: BoxDecoration(
          color: c.bottomSurface,
          borderRadius: BorderRadius.circular(V2Radii.pill),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final tabWidth = constraints.maxWidth / tabs.length;
            final indicatorWidth = (tabWidth * 0.94).clamp(0.0, 90.0);
            final indicatorLeft =
                tabWidth * selectedIndex + (tabWidth - indicatorWidth) / 2;

            return Stack(
              alignment: Alignment.centerLeft,
              children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  left: indicatorLeft,
                  top: 0,
                  bottom: 0,
                  width: indicatorWidth,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.navSelected,
                      borderRadius: BorderRadius.circular(V2Radii.pill),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (final tab in tabs)
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onSelect(tab),
                          child: Semantics(
                            label: _labelFor(tab),
                            selected: tab == selected,
                            button: true,
                            child: Center(
                              child: AnimatedScale(
                                scale: tab == selected ? 1.08 : 1.0,
                                duration: const Duration(milliseconds: 200),
                                curve: Curves.easeOut,
                                child: V2SvgIcon(
                                  svg: _svgFor(tab),
                                  size: 24,
                                  color: tab == selected
                                      ? c.textPrimary
                                      : c.textSecondary.withValues(alpha: 0.7),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
