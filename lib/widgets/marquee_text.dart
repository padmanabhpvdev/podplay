import 'package:flutter/material.dart';

class MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final double gap;
  final double speed;
  final Duration pause;
  final Alignment alignment;

  const MarqueeText({
    super.key,
    required this.text,
    this.style,
    this.gap = 40,
    this.speed = 40,
    this.pause = const Duration(milliseconds: 1400),
    this.alignment = Alignment.centerLeft,
  });

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _travel = 0;
  double _pauseFraction = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this);
  }

  @override
  void didUpdateWidget(MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _controller.reset();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _configure(double travel) {
    _travel = travel;
    if (travel <= 0) {
      if (_controller.isAnimating) _controller.stop();
      _controller.value = 0;
      return;
    }

    final scrollMs = travel / widget.speed * 1000;
    final pauseMs = widget.pause.inMilliseconds;
    final totalMs = (scrollMs + pauseMs).round();
    _pauseFraction = totalMs > 0 ? pauseMs / totalMs : 0;

    final duration = Duration(milliseconds: totalMs);
    if (_controller.duration != duration) {
      _controller.duration = duration;
      _controller.repeat();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  double _offsetFor(double value) {
    if (_travel <= 0 || _pauseFraction >= 1) return 0;
    if (value <= _pauseFraction) return 0;
    final scrollFraction = ((value - _pauseFraction) / (1 - _pauseFraction))
        .clamp(0.0, 1.0);
    return scrollFraction * _travel;
  }

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = DefaultTextStyle.of(
      context,
    ).style.merge(widget.style);
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: effectiveStyle),
          maxLines: 1,
          textDirection: textDirection,
          textScaler: textScaler,
        )..layout();
        final textWidth = painter.width;
        final textHeight = painter.height;

        if (textWidth <= maxWidth) {
          _configure(0);
          return SizedBox(
            height: textHeight,
            child: Align(
              alignment: widget.alignment,
              child: Text(
                widget.text,
                maxLines: 1,
                softWrap: false,
                style: effectiveStyle,
              ),
            ),
          );
        }

        final travel = textWidth + widget.gap;
        _configure(travel);

        return SizedBox(
          width: maxWidth,
          height: textHeight,
          child: ClipRect(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                return Transform.translate(
                  offset: Offset(-_offsetFor(_controller.value), 0),
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    minWidth: 0,
                    maxWidth: double.infinity,
                    child: child,
                  ),
                );
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    widget.text,
                    maxLines: 1,
                    softWrap: false,
                    style: effectiveStyle,
                  ),
                  SizedBox(width: widget.gap),
                  Text(
                    widget.text,
                    maxLines: 1,
                    softWrap: false,
                    style: effectiveStyle,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
