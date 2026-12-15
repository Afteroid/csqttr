import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'glass.dart';
import 'palette.dart';

const v2Label = TextStyle(
  fontSize: 15,
  fontWeight: FontWeight.w600,
  height: 1.35,
);
const v2Heading = TextStyle(
  fontSize: 20,
  fontWeight: FontWeight.w800,
  height: 1.3,
);

class CsqttPanel extends StatelessWidget {
  const CsqttPanel({
    super.key,
    required this.child,
    this.radius = 16,
    this.padding = EdgeInsets.zero,
    this.onTap,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: CsqttColors.of(context).bottomSurface,
    borderRadius: BorderRadius.circular(radius),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      splashFactory: NoSplash.splashFactory,
      child: Padding(padding: padding, child: child),
    ),
  );
}

class FrostButton extends StatelessWidget {
  const FrostButton({
    super.key,
    required this.child,
    required this.onTap,
    this.color,
    this.radius = 14,
    this.height = 44,
    this.padding = const EdgeInsets.symmetric(horizontal: 14),
    this.blur = true,
    this.semanticsLabel,
    this.selected,
  });

  final Widget child;
  final VoidCallback? onTap;
  final Color? color;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double height;
  final bool blur;
  final String? semanticsLabel;
  final bool? selected;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: semanticsLabel,
    button: true,
    selected: selected,
    enabled: onTap != null,
    child: Glass(
      color: color ?? CsqttColors.of(context).field,
      radius: radius,
      sigma: blur ? 11 : 0,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        child: SizedBox(
          height: height,
          child: Padding(
            padding: padding,
            child: Center(
              widthFactor: 1,
              child: ExcludeSemantics(
                excluding: semanticsLabel != null,
                child: child,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class CsqttSwitch extends StatelessWidget {
  const CsqttSwitch({
    super.key,
    required this.label,
    required this.value,
    this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = CsqttColors.of(context);
    return Semantics(
      label: label,
      toggled: value,
      enabled: onChanged != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: SizedBox(
          height: 48,
          width: 48,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 48,
              height: 28,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                color: value ? colors.contrast : colors.field,
              ),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 170),
                curve: Curves.easeOutCubic,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: value ? colors.onContrast : colors.textSecondary,
                  ),
                  child: const SizedBox.square(dimension: 22),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class CsqttGeometry extends CustomPainter {
  CsqttGeometry(this.curves, this.color);

  final List<double>? curves;
  final Color color;

  static Path pathFor(Size size, List<double>? points) {
    final path = Path();
    if (points == null || points.isEmpty)
      return path..addOval(Offset.zero & size);
    path.moveTo(points[0] * size.width, points[1] * size.height);
    for (var i = 0; i + 7 < points.length; i += 8) {
      path.cubicTo(
        points[i + 2] * size.width,
        points[i + 3] * size.height,
        points[i + 4] * size.width,
        points[i + 5] * size.height,
        points[i + 6] * size.width,
        points[i + 7] * size.height,
      );
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawPath(pathFor(size, curves), Paint()..color = color);

  @override
  bool shouldRepaint(CsqttGeometry oldDelegate) =>
      oldDelegate.curves != curves || oldDelegate.color != color;
}

Future<T?> frostMenu<T>(
  BuildContext anchor, {
  required double width,
  required Widget child,
  bool flushRight = false,
}) {
  final overlay =
      Navigator.of(anchor).overlay!.context.findRenderObject()! as RenderBox;
  final box = anchor.findRenderObject()! as RenderBox;
  final offset = box.localToGlobal(Offset.zero, ancestor: overlay);
  final safe = MediaQuery.paddingOf(anchor);
  final menuWidth = width.clamp(0, overlay.size.width).toDouble();
  final left = flushRight
      ? overlay.size.width - menuWidth
      : (offset.dx + box.size.width - menuWidth)
            .clamp(0, overlay.size.width - menuWidth)
            .toDouble();
  final top = (offset.dy + box.size.height + (flushRight ? 16 : 8))
      .clamp(
        safe.top,
        math.max(safe.top, overlay.size.height - 270 - safe.bottom),
      )
      .toDouble();
  return showGeneralDialog<T>(
    context: anchor,
    barrierDismissible: true,
    barrierLabel: 'Закрыть',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 145),
    pageBuilder: (context, _, _) => Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          width: menuWidth,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .23),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Glass(
              color: CsqttColors.of(context).bottomSurface,
              radius: 20,
              grouped: false,
              sigma: 14,
              pauseBlurDuringTransition: true,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: overlay.size.height - top - safe.bottom,
                ),
                child: SingleChildScrollView(child: child),
              ),
            ),
          ),
        ),
      ],
    ),
    transitionBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}
