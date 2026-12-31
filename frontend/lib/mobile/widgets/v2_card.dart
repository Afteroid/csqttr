// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';

import 'package:flutter/material.dart';

import 'v2_tokens.dart';

class V2Card extends StatefulWidget {
  const V2Card({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.color,
    this.borderRadius = V2Radii.row,
    this.borderColor,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    this.margin,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? color;
  final double borderRadius;
  final Color? borderColor;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;

  @override
  State<V2Card> createState() => _V2CardState();
}

class _V2CardState extends State<V2Card> {
  bool _pressed = false;
  Timer? _pressTimer;

  void _onTapDown() {
    _pressTimer?.cancel();
    _pressTimer = Timer(const Duration(milliseconds: 70), () {
      if (mounted && !_pressed) {
        setState(() => _pressed = true);
      }
    });
  }

  void _onTapRelease() {
    _pressTimer?.cancel();
    _pressTimer = null;
    if (_pressed && mounted) {
      setState(() => _pressed = false);
    }
  }

  @override
  void dispose() {
    _pressTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final interactive = widget.onTap != null || widget.onLongPress != null;
    final radius = BorderRadius.circular(widget.borderRadius);

    final BoxDecoration decoration = BoxDecoration(
      color: widget.color ?? c.bottomSurface,
      borderRadius: radius,
      border: widget.borderColor != null
          ? Border.all(color: widget.borderColor!, width: 1)
          : null,
    );

    final Widget container = Container(
      margin: widget.margin,
      decoration: decoration,
      padding: widget.padding,
      child: widget.child,
    );

    if (!interactive) return container;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _onTapDown(),
      onTapUp: (_) => _onTapRelease(),
      onTapCancel: _onTapRelease,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _pressed ? 0.985 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: container,
      ),
    );
  }
}
