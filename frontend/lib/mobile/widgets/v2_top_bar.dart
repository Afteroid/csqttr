// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'package:flutter/material.dart';

import 'v2_buttons.dart';
import 'v2_icons.dart';
import 'v2_tokens.dart';

class V2TopBar extends StatelessWidget {
  const V2TopBar({
    super.key,
    this.version,
    this.title,
    this.onBack,
    this.onSettings,
    this.onVersionClick,
    this.actions = const [],
  });

  final String? version;
  final String? title;
  final VoidCallback? onBack;
  final VoidCallback? onSettings;
  final VoidCallback? onVersionClick;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);

    return SizedBox(
      height: V2Sizes.topBarHeight,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onBack != null)
                  V2BackButton(onPressed: onBack!)
                else if (version != null)
                  V2VersionPill(version: version!, onTap: onVersionClick),
              ],
            ),
          ),
          if (title != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 108),
              child: Text(
                title!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: V2Fonts.version,
                  color: c.textPrimary,
                  fontSize: 18,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < actions.length; i++) ...[
                  if (i > 0) const SizedBox(width: 12),
                  actions[i],
                ],
                if (onSettings != null) ...[
                  if (actions.isNotEmpty) const SizedBox(width: 12),
                  V2CircleIconButton(
                    key: const ValueKey('v2_settings_button'),
                    svgIcon: V2Icons.settings,
                    onPressed: onSettings!,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class V2VersionPill extends StatelessWidget {
  const V2VersionPill({super.key, required this.version, this.onTap});

  final String version;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return Material(
      color: c.bottomSurface,
      borderRadius: BorderRadius.circular(V2Radii.pill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(V2Radii.pill),
        splashColor: Colors.transparent,
        highlightColor: Colors.white.withValues(alpha: 0.05),
        child: Container(
          constraints: const BoxConstraints(minWidth: 88),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
          child: Text(
            version,
            textAlign: TextAlign.center,
            maxLines: 1,
            style: TextStyle(
              fontFamily: V2Fonts.version,
              color: c.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
        ),
      ),
    );
  }
}
