import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'palette.dart';

const glassTintOpacity = .43;

class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    required this.color,
    this.radius = 32,
    this.sigma = 19,
    this.grouped = true,
    this.pauseBlurDuringTransition = false,
  });

  final Widget child;
  final Color color;
  final double radius;
  final double sigma;
  final bool grouped;
  final bool pauseBlurDuringTransition;

  static final _filters = <double, ui.ImageFilter>{};

  @override
  Widget build(BuildContext context) {
    final reduceMotion =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.highContrastOf(context);
    final content = Material(
      color: reduceMotion ? color : color.withValues(alpha: glassTintOpacity),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: CsqttColors.of(context).textPrimary.withValues(alpha: .13),
          ),
        ),
        child: RepaintBoundary(child: child),
      ),
    );
    if (reduceMotion || sigma == 0) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: content,
      );
    }
    final filter = _filters.putIfAbsent(
      sigma,
      () => ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
    );
    Widget surface(Widget child, {required bool blur}) => ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: grouped
          ? BackdropFilter.grouped(filter: filter, enabled: blur, child: child)
          : BackdropFilter(filter: filter, enabled: blur, child: child),
    );

    final animation = pauseBlurDuringTransition
        ? ModalRoute.of(context)?.animation
        : null;
    if (animation == null) return surface(content, blur: true);
    return AnimatedBuilder(
      animation: animation,
      child: content,
      builder: (context, child) => surface(child!, blur: animation.isCompleted),
    );
  }
}

class CsqttIcon extends StatelessWidget {
  const CsqttIcon(this.asset, {super.key, this.size = 24, this.color});
  final String asset;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/icons/$asset.svg',
    width: size,
    height: size,
    colorFilter: ColorFilter.mode(
      color ?? CsqttColors.of(context).textPrimary,
      BlendMode.srcIn,
    ),
  );
}

class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.tooltip,
    required this.onTap,
    required this.child,
    this.blur = true,
  });
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;
  final bool blur;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Semantics(
      button: true,
      label: tooltip,
      child: Glass(
        color: CsqttColors.of(context).bottomSurface,
        radius: 22,
        sigma: blur ? 19 : 0,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox.square(dimension: 44, child: Center(child: child)),
        ),
      ),
    ),
  );
}

Future<T?> glassDialog<T>(
  BuildContext context,
  Widget Function(BuildContext) body,
) => showDialog<T>(
  context: context,
  builder: (context) => Dialog(
    backgroundColor: Colors.transparent,
    clipBehavior: Clip.none,
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    child: BackdropGroup(
      child: Glass(
        color: CsqttColors.of(context).surface,
        radius: 26,
        sigma: 14,
        grouped: false,
        pauseBlurDuringTransition: true,
        child: Padding(padding: const EdgeInsets.all(20), child: body(context)),
      ),
    ),
  ),
);
