// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'package:flutter/material.dart';

class V2Animations {
  V2Animations._();

  static const Duration screenDuration = Duration(milliseconds: 220);
  static const Duration tabDuration = Duration(milliseconds: 220);
  static const Duration dialogDuration = Duration(milliseconds: 200);
  static const Duration menuDuration = Duration(milliseconds: 170);

  static const Curve enterCurve = Curves.easeOutCubic;
  static const Curve exitCurve = Curves.easeInCubic;

  /// Горизонтальный сдвиг + fade для экранов/маршрутов:
  /// выезд справа налево (`Offset(dx * direction, 0) -> Offset.zero`) с плавным fade.
  static Widget buildWindowTransition(
    BuildContext context,
    Animation<double> animation,
    Widget child, {
    double direction = 1.0,
    double dx = 0.08,
  }) {
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: Offset(dx * direction, 0),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
    );
  }

  /// Переход для диалогов: fade + мягкий scale (от 0.94 до 1.0).
  static Widget dialogTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutQuart,
      reverseCurve: exitCurve,
    );
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
        child: child,
      ),
    );
  }

  /// Переход для нижней шторки версии: выезд снизу вверх.
  static Widget bottomSheetTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: exitCurve,
    );
    return FadeTransition(
      opacity: Tween<double>(begin: 0.4, end: 1.0).animate(curved),
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 1),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }

  static Route<T> pageRoute<T>({required WidgetBuilder builder}) {
    return PageRouteBuilder<T>(
      transitionDuration: screenDuration,
      reverseTransitionDuration: screenDuration,
      pageBuilder: (context, animation, secondaryAnimation) => builder(context),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: enterCurve,
          reverseCurve: exitCurve,
        );
        return buildWindowTransition(context, curved, child);
      },
    );
  }

  static Widget tabSwitcher({
    required int currentIndex,
    required List<Widget> children,
  }) {
    return V2TabSwitcher(index: currentIndex, children: children);
  }

  static Widget overlaySwitcher({
    required Widget child,
    ValueKey<String>? skipKey,
  }) {
    return AnimatedSwitcher(
      duration: screenDuration,
      reverseDuration: screenDuration,
      switchInCurve: enterCurve,
      switchOutCurve: exitCurve,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        fit: StackFit.expand,
        children: [...previousChildren, ?currentChild],
      ),
      transitionBuilder: (child, animation) {
        if (skipKey != null && child.key == skipKey) {
          return child;
        }
        return _OverlayMotionFreeze(
          animation: animation,
          child: Builder(
            builder: (context) =>
                buildWindowTransition(context, animation, child, dx: 0.08),
          ),
        );
      },
      child: child,
    );
  }

  static Widget popupTransition({
    required bool visible,
    Alignment alignment = Alignment.topRight,
    required Widget child,
  }) {
    final curve = visible ? enterCurve : exitCurve;
    return AnimatedScale(
      scale: visible ? 1.0 : 0.92,
      alignment: alignment,
      duration: menuDuration,
      curve: curve,
      child: AnimatedOpacity(
        duration: menuDuration,
        curve: curve,
        opacity: visible ? 1.0 : 0.0,
        child: child,
      ),
    );
  }
}

/// Замораживает `TickerMode` (и, соответственно, видеоплеер/вращающиеся бейджи)
/// внутри оверлея на время входной/выходной анимации переключения,
/// чтобы видео-текстура не мигала на фоне сдвига.
class _OverlayMotionFreeze extends StatefulWidget {
  const _OverlayMotionFreeze({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  State<_OverlayMotionFreeze> createState() => _OverlayMotionFreezeState();
}

class _OverlayMotionFreezeState extends State<_OverlayMotionFreeze> {
  bool _settled = false;

  @override
  void initState() {
    super.initState();
    _settled = widget.animation.status == AnimationStatus.completed;
    widget.animation.addStatusListener(_onStatus);
  }

  @override
  void didUpdateWidget(covariant _OverlayMotionFreeze oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      oldWidget.animation.removeStatusListener(_onStatus);
      _settled = widget.animation.status == AnimationStatus.completed;
      widget.animation.addStatusListener(_onStatus);
    }
  }

  void _onStatus(AnimationStatus status) {
    final next = status == AnimationStatus.completed;
    if (next != _settled && mounted) {
      setState(() => _settled = next);
    }
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_onStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TickerMode(enabled: _settled, child: widget.child);
  }
}

/// Переключатель вкладок с направленным горизонтальным сдвигом (Directional Slide + Fade).
/// Не перестраивает дерево вкладок на каждом кадре: использует GPU-анимации
/// `FadeTransition` + `SlideTransition` (`Offstage` для неактивных).
class V2TabSwitcher extends StatefulWidget {
  const V2TabSwitcher({super.key, required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<V2TabSwitcher> createState() => _V2TabSwitcherState();
}

class _V2TabSwitcherState extends State<V2TabSwitcher>
    with SingleTickerProviderStateMixin {
  static const Animation<Offset> _zeroOffset = AlwaysStoppedAnimation<Offset>(
    Offset.zero,
  );

  late final AnimationController _controller;
  late final CurvedAnimation _enterCurve;
  late final CurvedAnimation _exitCurve;
  late final Animation<double> _exitOpacity;
  late Animation<Offset> _enterSlide;
  late Animation<Offset> _exitSlide;

  late int _currentIndex;
  int? _previousIndex;
  double _direction = 1.0;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.index;
    _controller = AnimationController(
      vsync: this,
      duration: V2Animations.tabDuration,
      value: 1.0,
    )..addStatusListener(_onStatus);
    _enterCurve = CurvedAnimation(
      parent: _controller,
      curve: V2Animations.enterCurve,
    );
    _exitCurve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _exitOpacity = Tween<double>(begin: 1.0, end: 0.0).animate(_exitCurve);
    _rebuildSlideTweens();
  }

  void _rebuildSlideTweens() {
    _enterSlide = Tween<Offset>(
      begin: Offset(0.08 * _direction, 0),
      end: Offset.zero,
    ).animate(_enterCurve);
    _exitSlide = Tween<Offset>(
      begin: Offset.zero,
      end: Offset(-0.06 * _direction, 0),
    ).animate(_exitCurve);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed &&
        mounted &&
        _previousIndex != null) {
      setState(() => _previousIndex = null);
    }
  }

  @override
  void didUpdateWidget(covariant V2TabSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != _currentIndex) {
      _direction = widget.index > _currentIndex ? 1.0 : -1.0;
      _previousIndex = _currentIndex;
      _currentIndex = widget.index;
      _rebuildSlideTweens();
      _controller.forward(from: 0.0);
    }
    if (_previousIndex != null && _previousIndex! >= widget.children.length) {
      _previousIndex = null;
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onStatus);
    _enterCurve.dispose();
    _exitCurve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animating = _controller.isAnimating;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            _buildTab(i, animating),
        ],
      ),
    );
  }

  Widget _buildTab(int i, bool animating) {
    final isCurrent = i == _currentIndex;
    final isPrev = animating && i == _previousIndex;
    final visible = isCurrent || isPrev;

    final Animation<double> opacity;
    final Animation<Offset> position;
    if (isCurrent && animating) {
      opacity = _enterCurve;
      position = _enterSlide;
    } else if (isPrev) {
      opacity = _exitOpacity;
      position = _exitSlide;
    } else {
      opacity = kAlwaysCompleteAnimation;
      position = _zeroOffset;
    }

    return Offstage(
      offstage: !visible,
      child: FadeTransition(
        opacity: opacity,
        child: SlideTransition(
          position: position,
          child: TickerMode(
            enabled: isCurrent && !animating,
            child: IgnorePointer(
              ignoring: !isCurrent || animating,
              child: widget.children[i],
            ),
          ),
        ),
      ),
    );
  }
}
