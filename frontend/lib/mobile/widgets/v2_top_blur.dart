// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'v2_tokens.dart';

/// Прогрессивное размытие верхней зоны под `V2TopBar` при прокрутке.
/// На Impeller использует однопроходный шейдер `shaders/top_blur.frag`
/// с плавным попиксельным затуханием без ступенек; на Skia/в тестах —
/// единый мягкий fallback.
class V2ProgressiveTopBlur extends StatefulWidget {
  const V2ProgressiveTopBlur({
    super.key,
    required this.height,
    this.tint,
    this.opacity = 1.0,
  });

  final double height;
  final Color? tint;
  final double opacity;

  @override
  State<V2ProgressiveTopBlur> createState() => _V2ProgressiveTopBlurState();
}

class _V2ProgressiveTopBlurState extends State<V2ProgressiveTopBlur> {
  static ui.FragmentProgram? _program;
  static Future<ui.FragmentProgram?>? _loading;

  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    if (widget.opacity > 0.001 && ui.ImageFilter.isShaderFilterSupported) {
      unawaited(_ensureShader());
    }
  }

  @override
  void didUpdateWidget(covariant V2ProgressiveTopBlur oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.opacity > 0.001 &&
        _shader == null &&
        ui.ImageFilter.isShaderFilterSupported) {
      unawaited(_ensureShader());
    }
  }

  Future<void> _ensureShader() async {
    if (_program == null) {
      _loading ??= ui.FragmentProgram.fromAsset('shaders/top_blur.frag')
          .then<ui.FragmentProgram?>((p) {
            _program = p;
            return p;
          }, onError: (_, _) => null);
      await _loading;
    }
    if (mounted && _program != null && _shader == null) {
      setState(() => _shader = _program!.fragmentShader());
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final op = widget.opacity.clamp(0.0, 1.0);
    if (op <= 0.001) return const SizedBox.shrink();

    final c = V2ThemeScope.of(context);
    final base = widget.tint ?? c.background;
    final shader = _shader;

    if (shader != null && ui.ImageFilter.isShaderFilterSupported) {
      final mq = MediaQuery.of(context);
      final dpr = mq.devicePixelRatio;
      final topPx = mq.viewPadding.top * dpr;
      final widthPx = mq.size.width * dpr;
      final heightPx = widget.height * dpr;

      // Indices 0..1 reserved for u_size (set by Impeller).
      shader
        ..setFloat(2, op)
        ..setFloat(3, 8.5 * dpr)
        ..setFloat(4, base.r)
        ..setFloat(5, base.g)
        ..setFloat(6, base.b)
        ..setFloat(7, 0.88)
        ..setFloat(8, 0.0)
        ..setFloat(9, topPx)
        ..setFloat(10, widthPx)
        ..setFloat(11, heightPx);

      return IgnorePointer(
        child: SizedBox(
          height: widget.height,
          width: double.infinity,
          child: ClipRect(
            child: BackdropFilter(
              filter: ui.ImageFilter.shader(shader),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
    }

    // Fallback для Skia / widget-тестов.
    return IgnorePointer(
      child: Opacity(
        opacity: op,
        child: SizedBox(
          height: widget.height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipRect(
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 6.0, sigmaY: 6.0),
                  child: const SizedBox.expand(),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      base.withValues(alpha: 0.94),
                      base.withValues(alpha: 0.72),
                      base.withValues(alpha: 0.30),
                      base.withValues(alpha: 0.0),
                    ],
                    stops: const [0.0, 0.45, 0.78, 1.0],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Каркас экрана с прокруткой под фиксированной шапкой и прогрессивным блюром сверху.
/// Использует `ValueNotifier`, чтобы прокрутка не перестраивала список и верхнюю панель.
class V2ScrollHeaderScaffold extends StatefulWidget {
  const V2ScrollHeaderScaffold({
    super.key,
    required this.topBar,
    required this.child,
    this.blurTail = 44,
  });

  final Widget topBar;
  final Widget child;
  final double blurTail;

  @override
  State<V2ScrollHeaderScaffold> createState() => _V2ScrollHeaderScaffoldState();
}

class _V2ScrollHeaderScaffoldState extends State<V2ScrollHeaderScaffold> {
  final ValueNotifier<double> _blurOpacity = ValueNotifier<double>(0.0);

  @override
  void dispose() {
    _blurOpacity.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    final next = (notification.metrics.pixels / 28.0).clamp(0.0, 1.0);
    final cur = _blurOpacity.value;
    if ((next - cur).abs() > 0.015 ||
        (next == 0.0 && cur != 0.0) ||
        (next == 1.0 && cur != 1.0)) {
      _blurOpacity.value = next;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: widget.child,
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: RepaintBoundary(
            child: ValueListenableBuilder<double>(
              valueListenable: _blurOpacity,
              builder: (context, opacity, _) => V2ProgressiveTopBlur(
                height: V2Sizes.topBarHeight + widget.blurTail,
                opacity: opacity,
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: V2Sizes.screenPadding,
          right: V2Sizes.screenPadding,
          child: RepaintBoundary(child: widget.topBar),
        ),
      ],
    );
  }
}
