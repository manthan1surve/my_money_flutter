import 'dart:math' as math;
import 'package:flutter/material.dart';

class LoadingSpinner extends StatefulWidget {
  final double size;
  final double strokeWidth;
  final bool isFinishing;
  final VoidCallback? onFinishComplete;

  const LoadingSpinner({
    super.key,
    this.size = 22,
    this.strokeWidth = 3.5,
    this.isFinishing = false,
    this.onFinishComplete,
  });

  @override
  State<LoadingSpinner> createState() => _LoadingSpinnerState();
}

class _LoadingSpinnerState extends State<LoadingSpinner> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  bool _finishNotified = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    if (widget.isFinishing) {
      _completeCurrentCycle();
    } else {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant LoadingSpinner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isFinishing && !oldWidget.isFinishing) {
      _completeCurrentCycle();
    } else if (!widget.isFinishing && oldWidget.isFinishing) {
      _finishNotified = false;
      _controller.repeat();
    }
  }

  void _completeCurrentCycle() {
    if (_finishNotified) return;
    final current = _controller.value;
    // Complete at least a subtle remainder if already near 1.0, otherwise finish to 1.0
    final startFrom = current >= 0.98 ? 0.0 : current;
    _controller.forward(from: startFrom).whenComplete(() {
      if (mounted && widget.isFinishing && !_finishNotified) {
        _finishNotified = true;
        widget.onFinishComplete?.call();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: CustomPaint(
              painter: _SpinnerPainter(
                strokeWidth: widget.strokeWidth,
              ),
            ),
          ),
          builder: (context, child) {
            return Transform.rotate(
              angle: _controller.value * 2.0 * math.pi,
              child: child,
            );
          },
        ),
      ),
    );
  }
}

class _SpinnerPainter extends CustomPainter {
  final double strokeWidth;

  _SpinnerPainter({required this.strokeWidth});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    // The radius where the dots will be placed
    final orbitRadius = size.width / 2 - strokeWidth;

    // Define 3 dots at -90, 30, 150 degrees
    final angles = [ -math.pi / 2, math.pi / 6, 5 * math.pi / 6 ];
    final colors = [
      Colors.white,
      Colors.white.withValues(alpha: 0.5),
      Colors.white.withValues(alpha: 0.15),
    ];

    for (int i = 0; i < 3; i++) {
      final dotCenter = Offset(
        center.dx + orbitRadius * math.cos(angles[i]),
        center.dy + orbitRadius * math.sin(angles[i]),
      );
      
      final paint = Paint()
        ..color = colors[i]
        ..style = PaintingStyle.fill;

      // Draw a subtle glow for the brightest dot
      if (i == 0) {
        canvas.drawCircle(
          dotCenter, 
          strokeWidth * 1.5, 
          Paint()..color = Colors.white.withValues(alpha: 0.4)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3)
        );
      }
      
      canvas.drawCircle(dotCenter, strokeWidth, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SpinnerPainter oldDelegate) {
    return oldDelegate.strokeWidth != strokeWidth;
  }
}
