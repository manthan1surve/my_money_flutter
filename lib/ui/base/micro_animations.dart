import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Tactile spring-scale wrapper that provides immediate tactile feedback
/// on tap down and elastic release with light haptics, running completely
/// on the GPU compositor without triggering layout reflows.
class TactileScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final Duration duration;
  final Duration reverseDuration;
  final Curve curve;
  final Curve reverseCurve;
  final bool enableHaptics;
  final Duration scrollGraceWindow;
  final HitTestBehavior behavior;

  const TactileScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.95,
    this.duration = const Duration(milliseconds: 120),
    this.reverseDuration = const Duration(milliseconds: 160),
    this.curve = Curves.easeOutCubic,
    this.reverseCurve = Curves.easeOutCubic,
    this.enableHaptics = true,
    this.scrollGraceWindow = Duration.zero,
    this.behavior = HitTestBehavior.opaque,
  });

  @override
  State<TactileScale> createState() => _TactileScaleState();
}

class _TactileScaleState extends State<TactileScale> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnim;
  Timer? _graceTimer;
  bool _isPressed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      reverseDuration: widget.reverseDuration,
    );

    _scaleAnim = Tween<double>(begin: 1.0, end: widget.pressedScale).animate(
      CurvedAnimation(
        parent: _controller,
        curve: widget.curve,
        reverseCurve: widget.reverseCurve,
      ),
    );
  }

  @override
  void didUpdateWidget(covariant TactileScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pressedScale != widget.pressedScale) {
      _scaleAnim = Tween<double>(begin: 1.0, end: widget.pressedScale).animate(
        CurvedAnimation(
          parent: _controller,
          curve: widget.curve,
          reverseCurve: widget.reverseCurve,
        ),
      );
    }
  }

  @override
  void dispose() {
    _graceTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _handleTapDown(TapDownDetails details) {
    if (widget.onTap == null && widget.onLongPress == null) return;
    _graceTimer?.cancel();

    if (widget.scrollGraceWindow > Duration.zero) {
      _graceTimer = Timer(widget.scrollGraceWindow, () {
        if (!mounted) return;
        _isPressed = true;
        if (widget.enableHaptics) {
          HapticFeedback.lightImpact();
        }
        _controller.forward();
      });
    } else {
      _isPressed = true;
      if (widget.enableHaptics) {
        HapticFeedback.lightImpact();
      }
      _controller.forward();
    }
  }

  void _handleTapUp(TapUpDetails details) {
    _graceTimer?.cancel();
    if (_isPressed) {
      _isPressed = false;
      _controller.reverse();
    }
    widget.onTap?.call();
  }

  void _handleTapCancel() {
    _graceTimer?.cancel();
    if (_isPressed) {
      _isPressed = false;
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isInteractive = widget.onTap != null || widget.onLongPress != null;
    if (!isInteractive) {
      return widget.child;
    }

    return GestureDetector(
      onTapDown: _handleTapDown,
      onTapUp: _handleTapUp,
      onTapCancel: _handleTapCancel,
      onLongPress: widget.onLongPress != null
          ? () {
              if (widget.enableHaptics) {
                HapticFeedback.mediumImpact();
              }
              widget.onLongPress?.call();
            }
          : null,
      behavior: widget.behavior,
      child: ScaleTransition(
        scale: _scaleAnim,
        child: widget.child,
      ),
    );
  }
}

/// Animated counter that smoothly interpolates numerical values (e.g. balance,
/// income, expense) across state updates without jarring textual jumps.
class AnimatedNumberCounter extends StatelessWidget {
  final double value;
  final TextStyle? style;
  final Duration duration;
  final Curve curve;
  final String Function(double value) formatValue;

  const AnimatedNumberCounter({
    super.key,
    required this.value,
    required this.formatValue,
    this.style,
    this.duration = const Duration(milliseconds: 400),
    this.curve = Curves.easeOutCubic,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value),
      duration: duration,
      curve: curve,
      builder: (context, interpolatedValue, child) {
        return Text(
          formatValue(interpolatedValue),
          style: style,
        );
      },
    );
  }
}

