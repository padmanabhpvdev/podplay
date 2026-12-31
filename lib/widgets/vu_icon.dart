import 'dart:math' as math;

import 'package:flutter/material.dart';

class AnimatedVuIcon extends StatefulWidget {
  final double size;
  final Color color;
  final bool animating;

  const AnimatedVuIcon({
    super.key,
    this.size = 22,
    this.color = Colors.white,
    this.animating = true,
  });

  @override
  State<AnimatedVuIcon> createState() => _AnimatedVuIconState();
}

class _AnimatedVuIconState extends State<AnimatedVuIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.animating) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant AnimatedVuIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animating == oldWidget.animating) return;
    if (widget.animating) {
      _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => CustomPaint(
          painter: _VuBarsPainter(
            progress: _controller.value,
            color: widget.color,
          ),
        ),
      ),
    );
  }
}

class _VuBarsPainter extends CustomPainter {
  final double progress;
  final Color color;

  const _VuBarsPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    const barCount = 4;
    final barWidth = size.width * 0.16;
    final gap = (size.width - barCount * barWidth) / (barCount - 1);
    final maxHeight = size.height * 0.94;
    final minHeight = size.height * 0.26;
    final phase = progress * math.pi * 2;
    final paint = Paint()..color = color;

    for (var i = 0; i < barCount; i++) {
      final waveA = 0.5 + 0.5 * math.sin(phase + i * 1.17);
      final waveB = 0.5 + 0.5 * math.sin(phase * 2 - i * 0.83 + 0.6);
      final level = (waveA * 0.62 + waveB * 0.38).clamp(0.0, 1.0);
      final height = minHeight + (maxHeight - minHeight) * level;
      final left = i * (barWidth + gap);
      final top = (size.height - height) / 2;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, barWidth, height),
        Radius.circular(barWidth / 2),
      );
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _VuBarsPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}
