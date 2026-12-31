// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_locale.dart';
import 'v2_tokens.dart';

/// Пошаговый слайдер мощности 1-to-1 с `V2PowerSlider.kt`.
class V2PowerSlider extends StatefulWidget {
  const V2PowerSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.maxLimit,
    this.enabled = true,
    this.onInfo,
  });

  static const List<int> _allSteps = [10, 20, 30, 40, 50, 60, 70, 80, 90, 100];

  final int value;
  final ValueChanged<int> onChanged;
  final int? maxLimit;
  final bool enabled;
  final VoidCallback? onInfo;

  @override
  State<V2PowerSlider> createState() => _V2PowerSliderState();
}

class _V2PowerSliderState extends State<V2PowerSlider> {
  bool _interacting = false;

  List<int> get _validSteps {
    final cap = widget.maxLimit;
    final filtered = V2PowerSlider._allSteps
        .where((s) => cap == null || s <= cap)
        .toList();
    if (filtered.isEmpty) {
      return [(cap ?? 10).clamp(5, 100)];
    }
    return filtered;
  }

  int _snap(double raw, List<int> steps) {
    var best = steps.first;
    var bestDiff = (best - raw).abs();
    for (final s in steps) {
      final d = (s - raw).abs();
      if (d < bestDiff) {
        best = s;
        bestDiff = d;
      }
    }
    return best;
  }

  void _handleTouch(double localX, double width, List<int> steps) {
    if (!widget.enabled || steps.length <= 1) return;
    const thumbRadius = 10.0;
    final left = thumbRadius;
    final right = (width - thumbRadius).clamp(left + 1.0, width);
    final fraction = ((localX.clamp(left, right) - left) / (right - left))
        .clamp(0.0, 1.0);
    final minStep = steps.first;
    final maxStep = steps.last;
    final raw = minStep + fraction * (maxStep - minStep);
    final snapped = _snap(raw, steps);
    if (snapped != widget.value) {
      HapticFeedback.selectionClick();
      widget.onChanged(snapped);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final steps = _validSteps;
    final snappedVal = _snap(widget.value.toDouble(), steps);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onInfo,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    S.power,
                    style: TextStyle(
                      fontFamily: V2Fonts.display,
                      color: c.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (widget.onInfo != null) ...[
                    const SizedBox(width: 6),
                    Icon(
                      Icons.help_outline_rounded,
                      size: 16,
                      color: c.textMuted,
                    ),
                  ],
                ],
              ),
            ),
            Text(
              S.threadsCount(snappedVal),
              style: TextStyle(
                fontFamily: V2Fonts.display,
                color: c.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) {
                setState(() => _interacting = true);
                _handleTouch(d.localPosition.dx, width, steps);
              },
              onTapUp: (_) => setState(() => _interacting = false),
              onTapCancel: () => setState(() => _interacting = false),
              onHorizontalDragStart: (d) {
                setState(() => _interacting = true);
                _handleTouch(d.localPosition.dx, width, steps);
              },
              onHorizontalDragUpdate: (d) {
                _handleTouch(d.localPosition.dx, width, steps);
              },
              onHorizontalDragEnd: (_) => setState(() => _interacting = false),
              onHorizontalDragCancel: () =>
                  setState(() => _interacting = false),
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: snappedVal.toDouble()),
                duration: Duration(milliseconds: _interacting ? 60 : 180),
                curve: Curves.easeOutCubic,
                builder: (context, animVal, _) {
                  return SizedBox(
                    height: 34,
                    width: width,
                    child: CustomPaint(
                      painter: _PowerSliderPainter(
                        animatedValue: animVal,
                        steps: steps,
                        thumbRadius: _interacting ? 12.0 : 10.0,
                        trackColor: c.field,
                        activeColor: c.contrast,
                        dotInactiveColor: c.textMuted,
                        dotActiveColor: c.onContrast,
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ],
    );
  }
}

class _PowerSliderPainter extends CustomPainter {
  _PowerSliderPainter({
    required this.animatedValue,
    required this.steps,
    required this.thumbRadius,
    required this.trackColor,
    required this.activeColor,
    required this.dotInactiveColor,
    required this.dotActiveColor,
  });

  final double animatedValue;
  final List<int> steps;
  final double thumbRadius;
  final Color trackColor;
  final Color activeColor;
  final Color dotInactiveColor;
  final Color dotActiveColor;

  @override
  void paint(Canvas canvas, Size size) {
    const baseThumbRadius = 10.0;
    const trackHeight = 9.0;
    const dotRadius = 2.0;

    final left = baseThumbRadius;
    final right = (size.width - baseThumbRadius).clamp(left + 1.0, size.width);
    final trackSpan = right - left;
    final centerY = size.height / 2;

    final minStep = steps.first.toDouble();
    final maxStep = steps.last.toDouble();
    final fraction = maxStep > minStep
        ? ((animatedValue - minStep) / (maxStep - minStep)).clamp(0.0, 1.0)
        : 1.0;
    final thumbX = left + fraction * trackSpan;

    // Неактивный трек
    canvas.drawLine(
      Offset(left, centerY),
      Offset(right, centerY),
      Paint()
        ..color = trackColor
        ..strokeWidth = trackHeight
        ..strokeCap = StrokeCap.round,
    );

    // Активный трек
    if (thumbX > left) {
      canvas.drawLine(
        Offset(left, centerY),
        Offset(thumbX, centerY),
        Paint()
          ..color = activeColor
          ..strokeWidth = trackHeight
          ..strokeCap = StrokeCap.round,
      );
    }

    // Точки шагов
    if (steps.length > 1) {
      for (final step in steps) {
        final stepFrac = (step - minStep) / (maxStep - minStep);
        final dotX = left + stepFrac * trackSpan;
        final isActive = step <= animatedValue + 0.5;
        canvas.drawCircle(
          Offset(dotX, centerY),
          dotRadius,
          Paint()..color = isActive ? dotActiveColor : dotInactiveColor,
        );
      }
    }

    // Бегунок
    canvas.drawCircle(
      Offset(thumbX, centerY),
      thumbRadius,
      Paint()..color = activeColor,
    );
  }

  @override
  bool shouldRepaint(covariant _PowerSliderPainter oldDelegate) =>
      oldDelegate.animatedValue != animatedValue ||
      oldDelegate.thumbRadius != thumbRadius ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.steps != steps;
}
