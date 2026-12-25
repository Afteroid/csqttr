// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'v2_card.dart';
import 'v2_icons.dart';
import 'v2_tokens.dart';

class V2HeroCard extends StatelessWidget {
  const V2HeroCard({
    super.key,
    required this.title,
    required this.version,
    this.subtitle,
    this.showGithub = false,
    this.onGithubClick,
    this.onBadgeClick,
  });

  final String title;
  final String version;
  final String? subtitle;
  final bool showGithub;
  final VoidCallback? onGithubClick;
  final VoidCallback? onBadgeClick;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);

    return V2Card(
      color: c.bottomSurface,
      borderRadius: V2Radii.hero,
      padding: const EdgeInsets.all(18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: V2Fonts.display,
                    color: c.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontFamily: V2Fonts.display,
                      color: c.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                if (showGithub) ...[
                  const SizedBox(height: 8),
                  Material(
                    color: c.field,
                    borderRadius: BorderRadius.circular(V2Radii.pill),
                    child: InkWell(
                      onTap: onGithubClick,
                      borderRadius: BorderRadius.circular(V2Radii.pill),
                      splashColor: Colors.transparent,
                      highlightColor: Colors.white.withValues(alpha: 0.06),
                      child: SizedBox(
                        height: 34,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              V2SvgIcon(
                                svg: V2Icons.github,
                                size: V2Sizes.iconSmall,
                                color: c.textPrimary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'GitHub',
                                style: TextStyle(
                                  fontFamily: V2Fonts.display,
                                  color: c.textPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 14),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onBadgeClick,
            child: V2VersionBadge(version: version),
          ),
        ],
      ),
    );
  }
}

/// Вращающийся 9-лепестковый бейдж `V2VersionBadge` (Cookie9Sided) с горизонтальным текстом.
class V2VersionBadge extends StatefulWidget {
  const V2VersionBadge({
    super.key,
    required this.version,
    this.size = V2Sizes.versionBadge,
    this.background = V2Colors.inkDark,
    this.contentColor = V2Colors.onInkDark,
    this.rotating = true,
  });

  final String version;
  final double size;
  final Color background;
  final Color contentColor;
  final bool rotating;

  @override
  State<V2VersionBadge> createState() => _V2VersionBadgeState();
}

class _V2VersionBadgeState extends State<V2VersionBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    // 15 deg/s = 24 seconds per full rotation, matching BADGE_DEGREES_PER_SECOND = 15f
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 24),
    );
    if (widget.rotating) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant V2VersionBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rotating != widget.rotating) {
      if (widget.rotating) {
        _controller.repeat();
      } else {
        _controller.stop();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            RotationTransition(
              turns: _controller,
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(widget.size),
                  painter: Cookie9SidedPainter(color: widget.background),
                ),
              ),
            ),
            Text(
              widget.version,
              textAlign: TextAlign.center,
              maxLines: 1,
              style: TextStyle(
                fontFamily: V2Fonts.version,
                color: widget.contentColor,
                fontSize: 15,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class Cookie9SidedPainter extends CustomPainter {
  Cookie9SidedPainter({required this.color});

  final Color color;

  static final Path _unitPath = _buildCookiePath(sides: 9);

  static Path _buildCookiePath({required int sides}) {
    const samples = 180;
    const outer = 0.495;
    const inner = 0.425;
    final path = Path();
    for (var i = 0; i <= samples; i++) {
      final t = (i / samples) * 2 * math.pi;
      // Сглаженная форма 9-лепесткового печенья MaterialShapes.Cookie9Sided
      final wave = math.cos(sides * t);
      final r = inner + (outer - inner) * (0.5 + 0.5 * wave);
      final x = 0.5 + r * math.cos(t);
      final y = 0.5 + r * math.sin(t);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width, size.height);
    canvas.drawPath(
      _unitPath,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant Cookie9SidedPainter oldDelegate) =>
      oldDelegate.color != color;
}
