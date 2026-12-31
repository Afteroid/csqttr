// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:math' as math;
import 'dart:ui' as ui show Canvas, Image, PictureRecorder;

import 'package:flutter/material.dart';

import '../../service/connect.dart';
import 'v2_tokens.dart';

class V2FlowerButton extends StatefulWidget {
  const V2FlowerButton({
    super.key,
    required this.state,
    required this.onTap,
    this.size = V2Sizes.connectButton,
    this.enabled = true,
  });

  final ConnectState state;
  final VoidCallback onTap;
  final double size;
  final bool enabled;

  @override
  State<V2FlowerButton> createState() => _V2FlowerButtonState();
}

class _V2FlowerButtonState extends State<V2FlowerButton>
    with TickerProviderStateMixin {
  late final AnimationController _spinController;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  ui.Image? _bakedFlower;
  int _bakedPx = 0;
  Color? _bakedColor;
  int _pendingPx = 0;
  Color? _pendingColor;
  int _bakeGeneration = 0;

  @override
  void initState() {
    super.initState();
    // 90 deg/s = 4000ms per full revolution, matching V2FlowerButton.kt
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4000),
    );
    // 3.2s breathing period (1.6s half-cycle), matching BREATH_PERIOD_SECONDS = 3.2f
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    _pulseAnimation = Tween<double>(begin: 1.0, end: 1.05).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    _syncAnimations();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ensureBakedFlower();
  }

  @override
  void didUpdateWidget(covariant V2FlowerButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      _syncAnimations();
    }
    if (oldWidget.size != widget.size) {
      _ensureBakedFlower();
    }
  }

  void _ensureBakedFlower() {
    final c = V2ThemeScope.of(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final px = (widget.size * dpr).ceil().clamp(1, 2048);
    final color = c.flower;
    if (_bakedFlower != null && _bakedPx == px && _bakedColor == color) {
      if (_pendingPx != 0) {
        _bakeGeneration++;
        _pendingPx = 0;
        _pendingColor = null;
      }
      return;
    }
    if (_pendingPx == px && _pendingColor == color) {
      return;
    }
    _pendingPx = px;
    _pendingColor = color;
    final generation = ++_bakeGeneration;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder, Offset.zero & Size.square(widget.size));
    canvas.scale(dpr);
    BadgePainter(color: color).paint(canvas, Size.square(widget.size));
    final picture = recorder.endRecording();
    picture
        .toImage(px, px)
        .then(
          (image) {
            picture.dispose();
            if (!mounted || generation != _bakeGeneration) {
              image.dispose();
              return;
            }
            _bakedFlower?.dispose();
            setState(() {
              _bakedFlower = image;
              _bakedPx = px;
              _bakedColor = color;
              _pendingPx = 0;
              _pendingColor = null;
            });
          },
          onError: (Object _, StackTrace _) {
            picture.dispose();
            if (mounted && generation == _bakeGeneration) {
              _pendingPx = 0;
              _pendingColor = null;
            }
          },
        );
  }

  void _syncAnimations() {
    switch (widget.state) {
      case ConnectState.connecting:
      case ConnectState.disconnecting:
        _pulseController.stop();
        _pulseController.value = 0;
        if (!_spinController.isAnimating) {
          _spinController.repeat();
        }
      case ConnectState.connected:
        _spinController.stop();
        if (!_pulseController.isAnimating) {
          _pulseController.repeat(reverse: true);
        }
      case ConnectState.disconnected:
        _spinController.stop();
        _pulseController.stop();
        _pulseController.value = 0;
    }
  }

  @override
  void dispose() {
    _bakeGeneration++;
    _spinController.dispose();
    _pulseController.dispose();
    _bakedFlower?.dispose();
    _bakedFlower = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _ensureBakedFlower();
    final c = V2ThemeScope.of(context);
    final activeVisual = widget.state != ConnectState.disconnected;
    final iconColor = c.flower.computeLuminance() > 0.5
        ? const Color(0xFF141414)
        : V2Colors.onInkDark;
    final baked = _bakedFlower;

    return RepaintBoundary(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? widget.onTap : null,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              AnimatedBuilder(
                animation: Listenable.merge([
                  _spinController,
                  _pulseController,
                ]),
                child: RepaintBoundary(
                  child: baked != null
                      ? CustomPaint(
                          painter: _BakedImagePainter(baked),
                          size: Size.square(widget.size),
                        )
                      : CustomPaint(
                          painter: BadgePainter(color: c.flower),
                          size: Size.square(widget.size),
                        ),
                ),
                builder: (context, child) {
                  final scale = widget.state == ConnectState.connected
                      ? _pulseAnimation.value
                      : 1.0;
                  final angle = _spinController.value * 2 * math.pi;
                  return Transform.scale(
                    scale: scale,
                    child: Transform.rotate(angle: angle, child: child),
                  );
                },
              ),
              CustomPaint(
                size: Size.square(widget.size * 0.26),
                painter: _FlowerCenterIconPainter(
                  connected: activeVisual,
                  color: iconColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BakedImagePainter extends CustomPainter {
  _BakedImagePainter(this.image);

  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(covariant _BakedImagePainter oldDelegate) =>
      oldDelegate.image != image;
}

class _FlowerCenterIconPainter extends CustomPainter {
  _FlowerCenterIconPainter({required this.connected, required this.color});

  final bool connected;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    if (connected) {
      final boxSide = w * 0.55;
      final offset = (w - boxSide) / 2;
      final r = w * 0.12;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(offset, offset, boxSide, boxSide),
          Radius.circular(r),
        ),
        Paint()
          ..color = color
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
      return;
    }

    final playWidth = w * 0.58;
    final playHeight = h * 0.65;
    final left = (w - playWidth) / 2 + w * 0.05;
    final right = left + playWidth;
    final top = (h - playHeight) / 2;
    final bottom = top + playHeight;
    final midY = h / 2;

    final path = Path()
      ..moveTo(left, top)
      ..lineTo(left, bottom)
      ..lineTo(right, midY)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.16
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(covariant _FlowerCenterIconPainter oldDelegate) =>
      oldDelegate.connected != connected || oldDelegate.color != color;
}

class BadgePainter extends CustomPainter {
  final Color color;
  BadgePainter({required this.color});

  static final Path _path = _buildPath();

  static Path _buildPath() {
    final path = Path();
    path.moveTo(83.68, 4.56);
    path.cubicTo(87.62, -1.52, 96.86, -1.52, 100.80, 4.56);
    path.lineTo(110.25, 19.12);
    path.cubicTo(112.84, 23.11, 118.07, 24.74, 122.62, 22.96);
    path.lineTo(139.21, 16.49);
    path.cubicTo(146.14, 13.79, 153.61, 18.99, 153.07, 26.12);
    path.lineTo(151.76, 43.21);
    path.cubicTo(151.40, 47.89, 154.63, 52.15, 159.40, 53.27);
    path.lineTo(176.81, 57.36);
    path.cubicTo(184.07, 59.06, 186.92, 67.47, 182.10, 72.93);
    path.lineTo(170.53, 86.02);
    path.cubicTo(167.36, 89.61, 167.36, 94.87, 170.53, 98.46);
    path.lineTo(182.10, 111.55);
    path.cubicTo(186.92, 117.01, 184.07, 125.42, 176.81, 127.13);
    path.lineTo(159.40, 131.22);
    path.cubicTo(154.63, 132.34, 151.40, 136.59, 151.76, 141.28);
    path.lineTo(153.07, 158.37);
    path.cubicTo(153.61, 165.50, 146.14, 170.69, 139.21, 167.99);
    path.lineTo(122.62, 161.52);
    path.cubicTo(118.07, 159.75, 112.84, 161.37, 110.25, 165.36);
    path.lineTo(100.81, 179.93);
    path.cubicTo(96.86, 186.00, 87.62, 186.00, 83.68, 179.93);
    path.lineTo(74.23, 165.36);
    path.cubicTo(71.64, 161.37, 66.42, 159.75, 61.86, 161.52);
    path.lineTo(45.27, 167.99);
    path.cubicTo(38.35, 170.69, 30.87, 165.50, 31.42, 158.37);
    path.lineTo(32.73, 141.28);
    path.cubicTo(33.08, 136.59, 29.85, 132.34, 25.08, 131.22);
    path.lineTo(7.68, 127.13);
    path.cubicTo(0.42, 125.42, -2.44, 117.01, 2.39, 111.55);
    path.lineTo(13.95, 98.46);
    path.cubicTo(17.12, 94.87, 17.12, 89.61, 13.95, 86.02);
    path.lineTo(2.39, 72.93);
    path.cubicTo(-2.44, 67.47, 0.42, 59.06, 7.68, 57.36);
    path.lineTo(25.08, 53.27);
    path.cubicTo(29.85, 52.15, 33.08, 47.89, 32.73, 43.21);
    path.lineTo(31.42, 26.12);
    path.cubicTo(30.87, 18.99, 38.35, 13.79, 45.27, 16.49);
    path.lineTo(61.86, 22.96);
    path.cubicTo(66.42, 24.74, 71.64, 23.11, 74.23, 19.12);
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    const double designWidth = 189.36;
    const double designHeight = 187.52;

    final double scaleX = size.width / designWidth;
    final double scaleY = size.height / designHeight;
    final double scale = scaleX < scaleY ? scaleX : scaleY;

    final double dx = (size.width - designWidth * scale) / 2;
    final double dy = (size.height - designHeight * scale) / 2;

    canvas.translate(dx, dy);
    canvas.scale(scale, scale);

    canvas.save();
    canvas.translate(2.44, 1.52);

    final paint = Paint()
      ..style = PaintingStyle.fill
      ..color = color
      ..isAntiAlias = true;
    canvas.drawPath(_path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant BadgePainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
