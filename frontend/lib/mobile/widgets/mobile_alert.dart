// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/v2_tokens.dart';

enum AlertType { success, warning, info }

class CustomAlert {
  static OverlayEntry? _active;

  static void show(
    BuildContext context, {
    required String title,
    required String message,
    AlertType type = AlertType.info,
    OverlayState? overlay,
  }) {
    final target = overlay ?? Overlay.of(context);
    _hideActive();

    late final OverlayEntry overlayEntry;
    overlayEntry = OverlayEntry(
      builder: (context) => _MobileAlertWidget(
        title: title,
        message: message,
        type: type,
        onDismiss: () {
          if (identical(_active, overlayEntry)) _active = null;
          try {
            overlayEntry.remove();
          } catch (_) {}
        },
      ),
    );

    _active = overlayEntry;
    target.insert(overlayEntry);
  }

  static void _hideActive() {
    final entry = _active;
    _active = null;
    if (entry == null) return;
    try {
      entry.remove();
    } catch (_) {}
  }
}

class _MobileAlertWidget extends StatefulWidget {
  const _MobileAlertWidget({
    required this.title,
    required this.message,
    required this.type,
    required this.onDismiss,
  });

  final String title;
  final String message;
  final AlertType type;
  final VoidCallback onDismiss;

  @override
  State<_MobileAlertWidget> createState() => _MobileAlertWidgetState();
}

class _MobileAlertWidgetState extends State<_MobileAlertWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _slide;
  late final Animation<double> _fade;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    final curve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, -0.35),
      end: Offset.zero,
    ).animate(curve);
    _fade = Tween<double>(begin: 0, end: 1).animate(curve);

    _controller.forward();
    _hideTimer = Timer(const Duration(seconds: 4), () async {
      if (!mounted) return;
      await _controller.reverse();
      widget.onDismiss();
    });
  }

  Future<void> _dismiss() async {
    _hideTimer?.cancel();
    await _controller.reverse();
    widget.onDismiss();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final accent = switch (widget.type) {
      AlertType.success => c.success,
      AlertType.warning => c.warning,
      AlertType.info => c.textPrimary,
    };
    final icon = switch (widget.type) {
      AlertType.success => Icons.check_circle_rounded,
      AlertType.warning => Icons.warning_amber_rounded,
      AlertType.info => Icons.info_rounded,
    };

    final topInset = MediaQuery.paddingOf(context).top + 12;

    return Positioned(
      top: topInset,
      left: 16,
      right: 16,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SlideTransition(
            position: _slide,
            child: FadeTransition(
              opacity: _fade,
              child: Material(
                color: Colors.transparent,
                child: GestureDetector(
                  onTap: _dismiss,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: c.bottomSurface,
                      borderRadius: BorderRadius.circular(V2Radii.card),
                      border: Border.all(
                        color: c.outline.withValues(alpha: 0.8),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(icon, size: 20, color: accent),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.title,
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (widget.message.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  widget.message,
                                  style: TextStyle(
                                    color: c.textSecondary,
                                    fontSize: 12,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
