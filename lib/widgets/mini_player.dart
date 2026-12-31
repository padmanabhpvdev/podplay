import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../main.dart' show audioHandlerNotifier;
import '../pages/playerpage.dart' show openNowPlaying;
import '../services/audio_handler.dart';
import 'artwork.dart';
import 'marquee_text.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MusicAudioHandler?>(
      valueListenable: audioHandlerNotifier,
      builder: (context, handler, _) {
        if (handler == null) return const SizedBox.shrink();

        return StreamBuilder<MediaItem?>(
          stream: handler.mediaItem,
          initialData: handler.mediaItem.value,
          builder: (context, itemSnapshot) {
            final item = itemSnapshot.data;
            return AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.bottomCenter,
              clipBehavior: Clip.hardEdge,
              child: item == null
                  ? const SizedBox(width: double.infinity, height: 0)
                  : StreamBuilder<PlaybackState>(
                      stream: handler.playbackState,
                      initialData: handler.playbackState.value,
                      builder: (context, stateSnapshot) {
                        final state = stateSnapshot.data;
                        final playing = state?.playing ?? false;
                        final processing = state?.processingState;
                        final loading =
                            processing == AudioProcessingState.loading ||
                            processing == AudioProcessingState.buffering;

                        return StreamBuilder<Duration>(
                          stream: AudioService.position,
                          builder: (context, positionSnapshot) {
                            final position =
                                positionSnapshot.data ?? Duration.zero;
                            final duration = item.duration;
                            final maxMs = duration?.inMilliseconds ?? 0;
                            final progress = maxMs > 0
                                ? (position.inMilliseconds / maxMs).clamp(
                                    0.0,
                                    1.0,
                                  )
                                : 0.0;

                            return _MiniPlayerBar(
                              key: const ValueKey('mini-player-bar'),
                              handler: handler,
                              item: item,
                              playing: playing,
                              loading: loading,
                              progress: progress,
                            );
                          },
                        );
                      },
                    ),
            );
          },
        );
      },
    );
  }
}

class _MiniPlayerBar extends StatefulWidget {
  final MusicAudioHandler handler;
  final MediaItem item;
  final bool playing;
  final bool loading;
  final double progress;

  const _MiniPlayerBar({
    super.key,
    required this.handler,
    required this.item,
    required this.playing,
    required this.loading,
    required this.progress,
  });

  @override
  State<_MiniPlayerBar> createState() => _MiniPlayerBarState();
}

class _MiniPlayerBarState extends State<_MiniPlayerBar> {
  double _dragOffset = 0;

  void _openPlayer() {
    openNowPlaying(context);
  }

  void _onDragUpdate(DragUpdateDetails details) {
    setState(() {
      _dragOffset = (_dragOffset + details.delta.dy).clamp(-24.0, 48.0);
    });
  }

  void _onDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final offset = _dragOffset;
    setState(() => _dragOffset = 0);
    if (velocity < -300 || offset < -28) {
      _openPlayer();
    } else if (velocity > 300 || offset > 32) {
      widget.handler.stopAndClear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _openPlayer,
      onVerticalDragUpdate: _onDragUpdate,
      onVerticalDragEnd: _onDragEnd,
      onVerticalDragCancel: () => setState(() => _dragOffset = 0),
      child: Transform.translate(
        offset: Offset(0, _dragOffset.clamp(-14.0, 96.0) * 0.45),
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Theme.of(context).colorScheme.surface,
                Theme.of(context).colorScheme.surfaceContainerHighest,
              ],
            ),
            border: Border(
              top: BorderSide(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.08)),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _RgbSeekBar(progress: widget.progress, active: widget.playing),
              SizedBox(
                height: 64,
                child: Row(
                  children: [
                    const SizedBox(width: 10),
                    Artwork(
                      url: item.artUri?.toString(),
                      size: 52,
                      radius: 12,
                      iconSize: 24,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MarqueeText(
                            text: item.title,
                            gap: 36,
                            speed: 30,
                            pause: const Duration(milliseconds: 1000),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            item.artist ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white.withValues(alpha: 0.55),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.loading)
                      const SizedBox(
                        width: 44,
                        height: 44,
                        child: Center(
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          ),
                        ),
                      )
                    else
                      Material(
                        color: Colors.white.withValues(alpha: 0.08),
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: IconButton(
                          iconSize: 26,
                          color: Colors.white,
                          icon: Icon(
                            widget.playing
                                ? LucideIcons.pause
                                : LucideIcons.play,
                          ),
                          tooltip: widget.playing ? 'Pause' : 'Play',
                          onPressed: () => widget.playing
                              ? widget.handler.pause()
                              : widget.handler.play(),
                        ),
                      ),
                    IconButton(
                      iconSize: 28,
                      icon: const Icon(LucideIcons.skipForward),
                      tooltip: 'Next',
                      onPressed: () => widget.handler.skipToNext(),
                    ),
                    const SizedBox(width: 2),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RgbSeekBar extends StatefulWidget {
  final double progress;
  final bool active;

  const _RgbSeekBar({required this.progress, this.active = true});

  @override
  State<_RgbSeekBar> createState() => _RgbSeekBarState();
}

class _RgbSeekBarState extends State<_RgbSeekBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
    if (widget.active) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant _RgbSeekBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active == oldWidget.active) return;
    if (widget.active) {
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
      height: 2,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: Colors.white.withValues(alpha: 0.08)),
              AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final theme = Theme.of(context);
                  return CustomPaint(
                    painter: _RgbSeekBarPainter(
                      progress: widget.progress,
                      phase: _controller.value,
                      width: constraints.maxWidth,
                      primary: theme.colorScheme.primary,
                      secondary: theme.colorScheme.secondary,
                      tertiary: theme.colorScheme.tertiary,
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RgbSeekBarPainter extends CustomPainter {
  final double progress;
  final double phase;
  final double width;
  final Color primary;
  final Color secondary;
  final Color tertiary;

  const _RgbSeekBarPainter({
    required this.progress,
    required this.phase,
    required this.width,
    required this.primary,
    required this.secondary,
    required this.tertiary,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final filledWidth = size.width * progress.clamp(0.0, 1.0);
    if (filledWidth <= 0) return;

    final tileWidth = math.max(120.0, width * 0.55);
    final shift = phase * tileWidth;
    final shader = ui.Gradient.linear(
      Offset(shift, 0),
      Offset(shift + tileWidth, 0),
      [primary, secondary, tertiary, primary],
      const [0.0, 1 / 3, 2 / 3, 1.0],
      ui.TileMode.repeated,
    );

    final paint = Paint()..shader = shader;
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, filledWidth, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, filledWidth, size.height), paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RgbSeekBarPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.phase != phase ||
        oldDelegate.width != width;
  }
}
