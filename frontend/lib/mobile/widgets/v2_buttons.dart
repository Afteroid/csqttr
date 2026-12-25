// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'package:flutter/material.dart';

import 'v2_icons.dart';
import 'v2_tokens.dart';

enum V2PillStyle { primary, contrast, outline, danger }

class V2PillButton extends StatelessWidget {
  const V2PillButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.icon,
    this.style = V2PillStyle.contrast,
    this.enabled = true,
    this.loading = false,
    this.height = 54,
    this.horizontalPadding = 10,
    this.fontSize = 14,
  });

  final String text;
  final VoidCallback? onPressed;
  final IconData? icon;
  final V2PillStyle style;
  final bool enabled;
  final bool loading;
  final double height;
  final double horizontalPadding;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final active = enabled && !loading && onPressed != null;
    final Color bg;
    final Color fg;

    switch (style) {
      case V2PillStyle.primary:
        bg = active ? c.accent : c.accentSoft;
        fg = active ? c.onAccent : c.textMuted;
      case V2PillStyle.contrast:
        bg = active ? c.contrast : c.field;
        fg = active ? c.onContrast : c.textMuted;
      case V2PillStyle.outline:
        bg = active ? c.surfaceElevated : c.field;
        fg = active ? c.textPrimary : c.textMuted;
      case V2PillStyle.danger:
        bg = active
            ? V2Colors.dangerAction
            : V2Colors.dangerAction.withValues(alpha: 0.4);
        fg = active ? Colors.white : Colors.white.withValues(alpha: 0.5);
    }

    return SizedBox(
      height: height,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(V2Radii.button),
        child: InkWell(
          onTap: active ? onPressed : null,
          borderRadius: BorderRadius.circular(V2Radii.button),
          splashColor: Colors.transparent,
          highlightColor: Colors.white.withValues(alpha: 0.06),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (loading) ...[
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(fg),
                    ),
                  ),
                  const SizedBox(width: 8),
                ] else if (icon != null) ...[
                  Icon(icon, size: 20, color: fg),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: fontSize,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class V2CircleIconButton extends StatelessWidget {
  const V2CircleIconButton({
    super.key,
    this.icon,
    this.svgIcon,
    required this.onPressed,
    this.tooltip,
    this.size = V2Sizes.circleButton,
    this.iconSize = V2Sizes.circleButtonIcon,
    this.backgroundColor,
    this.iconColor,
    this.enabled = true,
  }) : assert(icon != null || svgIcon != null);

  final IconData? icon;
  final String? svgIcon;
  final VoidCallback onPressed;
  final String? tooltip;
  final double size;
  final double iconSize;
  final Color? backgroundColor;
  final Color? iconColor;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final bg = backgroundColor ?? c.surfaceElevated;
    final fg = enabled ? (iconColor ?? c.textPrimary) : c.textMuted;

    final btn = SizedBox(
      width: size,
      height: size,
      child: Material(
        color: bg,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: enabled ? onPressed : null,
          customBorder: const CircleBorder(),
          splashColor: Colors.transparent,
          highlightColor: Colors.white.withValues(alpha: 0.06),
          child: Center(
            child: svgIcon != null
                ? V2SvgIcon(svg: svgIcon!, size: iconSize, color: fg)
                : Icon(icon, size: iconSize, color: fg),
          ),
        ),
      ),
    );
    if (tooltip == null) return btn;
    return Tooltip(message: tooltip!, child: btn);
  }
}

class V2SquareIconButton extends StatelessWidget {
  const V2SquareIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 54,
    this.iconSize = 22,
    this.borderRadius = V2Radii.field,
    this.backgroundColor,
    this.iconColor,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String? tooltip;
  final double size;
  final double iconSize;
  final double borderRadius;
  final Color? backgroundColor;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final btn = SizedBox(
      width: size,
      height: size,
      child: Material(
        color: backgroundColor ?? c.surfaceElevated,
        borderRadius: BorderRadius.circular(borderRadius),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(borderRadius),
          splashColor: Colors.transparent,
          highlightColor: Colors.white.withValues(alpha: 0.06),
          child: Center(
            child: Icon(
              icon,
              size: iconSize,
              color: iconColor ?? c.textPrimary,
            ),
          ),
        ),
      ),
    );
    if (tooltip == null) return btn;
    return Tooltip(message: tooltip!, child: btn);
  }
}

class V2BackButton extends StatelessWidget {
  const V2BackButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return V2CircleIconButton(svgIcon: V2Icons.arrowLeft, onPressed: onPressed);
  }
}

class V2Chevron extends StatelessWidget {
  const V2Chevron({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return Icon(
      Icons.chevron_right_rounded,
      size: V2Sizes.iconMedium,
      color: color ?? c.textSecondary,
    );
  }
}
