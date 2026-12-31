// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'package:flutter/material.dart';

import '../widgets/v2_animations.dart';
import '../widgets/v2_buttons.dart';
import '../widgets/v2_tokens.dart';

void showMobileToast(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final c = V2ThemeScope.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        message,
        style: TextStyle(
          color: c.textPrimary,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
      backgroundColor: isError ? V2Colors.tagErrorBg : c.surfaceElevated,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(V2Radii.row),
      ),
      duration: const Duration(seconds: 3),
    ),
  );
}

/// Показывает, находятся ли виджеты внутри центрированной модалки (`c.bottomSurface`).
class V2ModalScope extends InheritedWidget {
  const V2ModalScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<V2ModalScope>() != null;

  @override
  bool updateShouldNotify(V2ModalScope oldWidget) => false;
}

Future<T?> showV2Dialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final colors = V2ThemeScope.of(context);
  final isDark = V2ThemeScope.isDarkOf(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.62),
    transitionDuration: V2Animations.dialogDuration,
    pageBuilder: (ctx, animation, secondaryAnimation) => V2ThemeScope(
      colors: colors,
      isDark: isDark,
      child: V2ModalScope(child: builder(ctx)),
    ),
    transitionBuilder: V2Animations.dialogTransition,
  );
}

Future<T?> showV2BottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final colors = V2ThemeScope.of(context);
  final isDark = V2ThemeScope.isDarkOf(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: false,
    enableDrag: true,
    isDismissible: barrierDismissible,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.58),
    constraints: const BoxConstraints(maxWidth: 480),
    builder: (ctx) => V2ThemeScope(
      colors: colors,
      isDark: isDark,
      child: V2ModalScope(child: builder(ctx)),
    ),
  );
}

/// Центрированное модальное окно в стиле FOCSQ V2 (карточка с заголовком Unbounded).
class V2DialogContainer extends StatelessWidget {
  const V2DialogContainer({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.headerTrailing,
    required this.child,
    this.actions,
    this.scrollable = true,
    this.maxHeightFraction = 0.86,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? headerTrailing;
  final Widget child;
  final Widget? actions;
  final bool scrollable;
  final double maxHeightFraction;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final mq = MediaQuery.of(context);
    final bottomInset = mq.viewInsets.bottom;
    final availableHeight = (mq.size.height - bottomInset - 32).clamp(
      220.0,
      mq.size.height * maxHeightFraction,
    );

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
        child: Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              constraints: BoxConstraints(
                maxWidth: 440,
                maxHeight: availableHeight,
              ),
              decoration: BoxDecoration(
                color: c.bottomSurface,
                borderRadius: BorderRadius.circular(V2Radii.sheet),
                border: Border.all(
                  color: c.outline.withValues(alpha: 0.7),
                  width: 1,
                ),
              ),
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: V2Fonts.unbounded,
                                  color: c.textPrimary,
                                  fontSize: 15.5,
                                  height: 1.2,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (subtitle != null && subtitle!.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  subtitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: c.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (headerTrailing != null) ...[
                        const SizedBox(width: 8),
                        headerTrailing!,
                      ],
                      const SizedBox(width: 8),
                      V2CircleIconButton(
                        icon: Icons.close_rounded,
                        size: 38,
                        iconSize: 18,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (scrollable)
                    Flexible(child: SingleChildScrollView(child: child))
                  else
                    Flexible(child: child),
                  if (actions != null) ...[
                    const SizedBox(height: 14),
                    actions!,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
