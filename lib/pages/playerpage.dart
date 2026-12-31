import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../main.dart' show audioHandlerNotifier;
import '../models/music_models.dart';
import '../services/audio_handler.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/artwork.dart';
import '../widgets/marquee_text.dart';
import 'queue_sheet.dart';

Route<void> nowPlayingRoute() {
  return PageRouteBuilder<void>(
    settings: const RouteSettings(name: '/now-playing'),
    transitionDuration: const Duration(milliseconds: 300),
    reverseTransitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (_, _, _) => const PlayerPage(),
    transitionsBuilder: (_, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 1),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      );
    },
  );
}

Future<void> openNowPlaying(BuildContext context) {
  return Navigator.of(context, rootNavigator: true).push(nowPlayingRoute());
}

const double _cascadeAngle = 0.24;
const double _cascadeSideFactor = 0.80;

double _cascadeSideOffset(double size, double maxWidth) {
  final sideSize = size * _cascadeSideFactor;
  final projectedHalfWidth = sideSize / 2 * math.cos(_cascadeAngle);
  final maxOffset = maxWidth / 2 - projectedHalfWidth - 2;
  return math.max(size * 0.12, math.min(maxOffset, size * 0.24));
}

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key});

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage>
    with SingleTickerProviderStateMixin {
  double? _dragValueMs;
  Offset? _doubleTapLocalPosition;
  String? _gestureHint;
  Timer? _gestureHintTimer;

  late final AnimationController _dragController;
  final ValueNotifier<double> _dragNotifier = ValueNotifier<double>(0);
  final ValueNotifier<Duration> _positionNotifier =
      ValueNotifier<Duration>(Duration.zero);
  StreamSubscription<Duration>? _positionSub;
  int _dragAnimToken = 0;
  double _dragX = 0;
  double _maxDrag = 120;

  @override
  void initState() {
    super.initState();
    _dragController = AnimationController.unbounded(vsync: this);
    _dragController.addListener(() {
      if (mounted) _setDragX(_dragController.value);
    });
    _positionSub = AudioService.position.listen((p) {
      _positionNotifier.value = p;
    });
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _gestureHintTimer?.cancel();
    _dragController.dispose();
    _dragNotifier.dispose();
    _positionNotifier.dispose();
    super.dispose();
  }

  void _setDragX(double value) {
    _dragX = value;
    _dragNotifier.value = value;
  }

  void _showGestureHint(String hint) {
    _gestureHintTimer?.cancel();
    setState(() => _gestureHint = hint);
    _gestureHintTimer = Timer(const Duration(milliseconds: 750), () {
      if (mounted) {
        setState(() => _gestureHint = null);
      }
    });
  }

  void _handleDoubleTapSeek(
    MusicAudioHandler handler, {
    required Duration position,
    required Duration duration,
    required double width,
  }) {
    final leftSide = (_doubleTapLocalPosition?.dx ?? width / 2) < width / 2;
    const stepMs = 10 * 1000;
    final maxMs = duration.inMilliseconds > 0
        ? duration.inMilliseconds
        : position.inMilliseconds;
    final currentMs = position.inMilliseconds;
    final targetMs = (currentMs + (leftSide ? -stepMs : stepMs)).clamp(
      0,
      maxMs > 0 ? maxMs : 0,
    );
    handler.seek(Duration(milliseconds: targetMs));
    HapticFeedback.lightImpact();
    _showGestureHint(leftSide ? '−10s' : '+10s');
  }

  bool _canSkip(MusicAudioHandler handler, int direction) {
    final items = handler.queue.value;
    final current = handler.mediaItem.value;
    if (items.isEmpty || current == null) return false;
    final index = items.indexWhere((item) => item.id == current.id);
    if (index < 0) return false;
    final repeatAll =
        handler.repeatNotifier.value == AudioServiceRepeatMode.all &&
        items.length > 1;
    return direction > 0
        ? index + 1 < items.length || repeatAll
        : index > 0 || repeatAll;
  }

  void _stopDragAnimation() {
    _dragAnimToken++;
    _dragController.stop();
  }

  void _animateSpringTo(
    double target, {
    double velocity = 0,
    double stiffness = 520,
    double dampingRatio = 0.78,
    VoidCallback? onComplete,
  }) {
    final token = ++_dragAnimToken;
    _dragController.stop();
    final simulation = SpringSimulation(
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: stiffness,
        ratio: dampingRatio,
      ),
      _dragX,
      target,
      velocity,
      tolerance: const Tolerance(distance: 0.4, velocity: 6),
    );
    _dragController.animateWith(simulation).then((_) {
      if (!mounted || token != _dragAnimToken) return;
      onComplete?.call();
    });
  }

  void _springBack({double velocity = 0}) {
    if (_dragX == 0 && velocity.abs() < 300) return;
    _animateSpringTo(0, velocity: velocity, stiffness: 520, dampingRatio: 0.7);
  }

  void _commitCarousel(
    MusicAudioHandler handler,
    int direction, {
    double velocity = 0,
  }) {
    if (!_canSkip(handler, direction)) {
      _springBack(velocity: velocity);
      return;
    }
    HapticFeedback.selectionClick();
    _stopDragAnimation();
    _setDragX(0);
    if (direction > 0) {
      handler.skipToNext();
    } else {
      handler.skipToPreviousTrack();
    }
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    _stopDragAnimation();
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    final next = (_dragX + details.delta.dx).clamp(-_maxDrag, _maxDrag);
    _setDragX(next);
  }

  void _onHorizontalDragEnd(MusicAudioHandler handler, DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final threshold = _maxDrag * 0.3;
    final wantsNext = _dragX < -threshold || velocity < -280;
    final wantsPrevious = _dragX > threshold || velocity > 280;

    if (wantsNext && _canSkip(handler, 1)) {
      _commitCarousel(handler, 1, velocity: velocity);
      return;
    }
    if (wantsPrevious && _canSkip(handler, -1)) {
      _commitCarousel(handler, -1, velocity: velocity);
      return;
    }
    _springBack(velocity: velocity);
  }

  void _handlePreviousButton(MusicAudioHandler handler, Duration position) {
    if (position > const Duration(seconds: 3)) {
      handler.seek(Duration.zero);
      return;
    }
    if (_canSkip(handler, -1)) {
      _commitCarousel(handler, -1);
    } else {
      handler.seek(Duration.zero);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MusicAudioHandler?>(
      valueListenable: audioHandlerNotifier,
      builder: (context, handler, _) {
        if (handler == null) {
          return Scaffold(
            backgroundColor: const Color(0xFF0A0A0C),
            appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0),
            body: const _PlayerMessage(
              icon: LucideIcons.hourglass,
              text: 'Preparing player...',
            ),
          );
        }

        return StreamBuilder<MediaItem?>(
          stream: handler.mediaItem,
          initialData: handler.mediaItem.value,
          builder: (context, itemSnapshot) {
            final item = itemSnapshot.data;
            if (item == null) {
              return Scaffold(
                backgroundColor: const Color(0xFF0A0A0C),
                appBar: AppBar(
                  backgroundColor: Colors.transparent,
                  elevation: 0,
                ),
                body: const _PlayerMessage(
                  icon: LucideIcons.music,
                  text: 'No song playing',
                ),
              );
            }

            return StreamBuilder<List<MediaItem>>(
              stream: handler.queue,
              initialData: handler.queue.value,
              builder: (context, queueSnapshot) {
                return ValueListenableBuilder<AudioServiceRepeatMode>(
                  valueListenable: handler.repeatNotifier,
                  builder: (context, repeatMode, _) {
                    final items = queueSnapshot.data ?? const <MediaItem>[];
                    var currentIndex = items.indexWhere((q) => q.id == item.id);
                    if (currentIndex < 0) currentIndex = 0;
                    final wrap =
                        repeatMode == AudioServiceRepeatMode.all &&
                        items.length > 1;
                    final previous = currentIndex > 0
                        ? items[currentIndex - 1]
                        : (wrap ? items.last : null);
                    final next = currentIndex + 1 < items.length
                        ? items[currentIndex + 1]
                        : (wrap ? items.first : null);

                    return StreamBuilder<PlaybackState>(
                      stream: handler.playbackState,
                      initialData: handler.playbackState.value,
                      builder: (context, stateSnapshot) {
                        final state = stateSnapshot.data;
                        final playing = state?.playing ?? false;
                        final processing = state?.processingState;
                        final loading =
                            processing == AudioProcessingState.loading ||
                            processing == AudioProcessingState.buffering;

                        return _buildPlayer(
                          context,
                          handler: handler,
                          item: item,
                          previous: previous,
                          next: next,
                          playing: playing,
                          loading: loading,
                        );
                      },
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildPlayer(
    BuildContext context, {
    required MusicAudioHandler handler,
    required MediaItem item,
    required MediaItem? previous,
    required MediaItem? next,
    required bool playing,
    required bool loading,
  }) {
    final duration = item.duration ?? Duration.zero;
    final maxMs = duration.inMilliseconds.toDouble();
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;

    return Scaffold(
      backgroundColor: const Color(0xFF09090B),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(LucideIcons.chevronDown),
          tooltip: 'Close player',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text(
          'NOW PLAYING',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 2.2,
            color: Colors.white70,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.listPlus),
            tooltip: 'Add to playlist',
            onPressed: () async {
              final song = Song(
                id: item.id,
                title: item.title,
                artist: item.artist ?? '',
                thumbnailUrl: item.artUri?.toString(),
                duration: item.duration,
              );
              final message = await showAddToPlaylistSheet(context, song);
              if (message != null && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(message),
                    duration: const Duration(seconds: 2),
                  ),
                );
              }
            },
          ),
        ],
      ),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 700) {
            Navigator.of(context).maybePop();
          }
        },
        onHorizontalDragStart: _onHorizontalDragStart,
        onHorizontalDragUpdate: _onHorizontalDragUpdate,
        onHorizontalDragEnd: (details) =>
            _onHorizontalDragEnd(handler, details),
        onHorizontalDragCancel: _springBack,
        child: Stack(
          children: [
            Positioned.fill(child: _Backdrop(artUri: item.artUri?.toString())),
            SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.only(top: topInset),
                child: Column(
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final artSize = math.max(
                            96.0,
                            math.min(
                              math.min(
                                constraints.maxWidth * 0.90,
                                constraints.maxHeight * 0.99,
                              ),
                              500.0,
                            ),
                          );
                          final sideOffset = _cascadeSideOffset(
                            artSize,
                            constraints.maxWidth,
                          );
                          _maxDrag = math.max(24.0, sideOffset * 1.5);
                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onDoubleTapDown: (details) =>
                                _doubleTapLocalPosition = details.localPosition,
                            onDoubleTap: () => _handleDoubleTapSeek(
                              handler,
                              position: _positionNotifier.value,
                              duration: duration,
                              width: constraints.maxWidth,
                            ),
                            child: ValueListenableBuilder<PlayerThumbnailMode>(
                              valueListenable: handler.thumbnailModeNotifier,
                              builder: (_, mode, _) =>
                                  ValueListenableBuilder<double>(
                                valueListenable: _dragNotifier,
                                builder: (_, dragX, _) => Center(
                                  child: RepaintBoundary(
                                    child: switch (mode) {
                                      PlayerThumbnailMode.single =>
                                        _SingleArtwork(
                                          item: item,
                                          size: artSize,
                                          dragX: dragX,
                                          loading: loading,
                                        ),
                                      PlayerThumbnailMode.stacked =>
                                        _ArtworkCascade(
                                          current: item,
                                          previous: previous,
                                          next: next,
                                          size: artSize,
                                          maxWidth: constraints.maxWidth,
                                          dragX: dragX,
                                          loading: loading,
                                          onPrevious: previous == null
                                              ? null
                                              : () => _commitCarousel(
                                                  handler,
                                                  -1,
                                                ),
                                          onNext: next == null
                                              ? null
                                              : () => _commitCarousel(
                                                  handler,
                                                  1,
                                                ),
                                        ),
                                      PlayerThumbnailMode.vinyl => _VinylArtwork(
                                          item: item,
                                          size: artSize,
                                          dragX: dragX,
                                          loading: loading,
                                          playing: playing,
                                        ),
                                    },
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Column(
                        children: [
                          MarqueeText(
                            text: item.title,
                            alignment: Alignment.center,
                            gap: 56,
                            speed: 36,
                            style: const TextStyle(
                              fontSize: 23,
                              fontWeight: FontWeight.w700,
                              height: 1.15,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            item.artist ?? 'Unknown artist',
                            maxLines: 1,
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              color: Colors.white.withValues(alpha: 0.62),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: ValueListenableBuilder<Duration>(
                        valueListenable: _positionNotifier,
                        builder: (context, position, _) => _ProgressBar(
                          position: position,
                          duration: duration,
                          dragValueMs: _dragValueMs,
                          onChanged: maxMs > 0
                              ? (value) => setState(() => _dragValueMs = value)
                              : null,
                          onChangeEnd: maxMs > 0
                              ? (value) {
                                  handler.seek(
                                    Duration(milliseconds: value.round()),
                                  );
                                  setState(() => _dragValueMs = null);
                                }
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    ListenableBuilder(
                      listenable: Listenable.merge([
                        handler.shuffleNotifier,
                        handler.repeatNotifier,
                      ]),
                      builder: (context, _) => _PlayerControls(
                        playing: playing,
                        loading: loading,
                        shuffleEnabled: handler.shuffleNotifier.value,
                        repeatMode: handler.repeatNotifier.value,
                        onToggleShuffle: handler.toggleShuffle,
                        onCycleRepeat: handler.cycleRepeatMode,
                        onPrevious: () => _handlePreviousButton(
                          handler,
                          _positionNotifier.value,
                        ),
                        onNext: () {
                          if (_canSkip(handler, 1)) {
                            _commitCarousel(handler, 1);
                          }
                        },
                        onPlayPause: () =>
                            playing ? handler.pause() : handler.play(),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Row(
                        children: [
                          Expanded(
                            child: _PlayerActionButton(
                              icon: LucideIcons.listMusic,
                              label: 'Queue',
                              onTap: () => showQueueSheet(
                                context,
                                handler,
                                initialTab: 0,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _PlayerActionButton(
                              icon: LucideIcons.sparkles,
                              label: 'Related',
                              onTap: () => showQueueSheet(
                                context,
                                handler,
                                initialTab: 1,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                  ],
                ),
              ),
            ),
            if (_gestureHint != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 160),
                      child: Container(
                        key: ValueKey(_gestureHint),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.35),
                              blurRadius: 18,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Text(
                          _gestureHint!,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Backdrop extends StatelessWidget {
  final String? artUri;

  const _Backdrop({this.artUri});

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xFF09090B)),
          if (artUri != null && artUri!.isNotEmpty)
            Opacity(
              opacity: 0.55,
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: Transform.scale(
                  scale: 1.2,
                  child: Image.network(
                    artUri!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.low,
                    cacheWidth: 360,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.28),
                  const Color(0xFF09090B).withValues(alpha: 0.45),
                  const Color(0xFF09090B).withValues(alpha: 0.96),
                ],
                stops: const [0.0, 0.48, 1.0],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.75, -0.95),
                radius: 1.15,
                colors: [primary.withValues(alpha: 0.28), Colors.transparent],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ArtworkCascade extends StatelessWidget {
  final MediaItem current;
  final MediaItem? previous;
  final MediaItem? next;
  final double size;
  final double maxWidth;
  final double dragX;
  final bool loading;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  const _ArtworkCascade({
    required this.current,
    required this.previous,
    required this.next,
    required this.size,
    required this.maxWidth,
    required this.dragX,
    required this.loading,
    this.onPrevious,
    this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: size * 1.04,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          final scale = Tween<double>(begin: 0.97, end: 1.0).animate(animation);
          return FadeTransition(
            opacity: animation,
            child: ScaleTransition(scale: scale, child: child),
          );
        },
        child: _buildCascade(context, key: ValueKey('cascade-${current.id}')),
      ),
    );
  }

  Widget _buildCascade(BuildContext context, {required Key key}) {
    const sideFactor = _cascadeSideFactor;
    final sideSize = size * sideFactor;
    final sideOffset = _cascadeSideOffset(size, maxWidth);
    final maxDrag = math.max(24.0, sideOffset * 1.5);
    final drag = dragX;

    double previousProgress = 0;
    double previousX = -sideOffset;
    if (drag >= 0) {
      previousProgress = (drag / maxDrag).clamp(0.0, 1.0);
      previousX = -sideOffset * (1 - previousProgress);
    } else {
      previousX = -sideOffset + drag;
    }

    double nextProgress = 0;
    double nextX = sideOffset;
    if (drag <= 0) {
      nextProgress = (-drag / maxDrag).clamp(0.0, 1.0);
      nextX = sideOffset * (1 - nextProgress);
    } else {
      nextX = sideOffset + drag;
    }

    final dragNorm = (drag.abs() / maxDrag).clamp(0.0, 1.0);
    final fadeRange = maxWidth * 0.45;
    final currentOpacity =
        1 - ((drag.abs() - maxDrag) / fadeRange).clamp(0.0, 1.0);
    final currentAngle = (drag / maxDrag).clamp(-1.0, 1.0) * -0.1;

    return SizedBox(
      key: key,
      height: size * 1.04,
      width: double.infinity,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (previous != null)
            _SideArtwork(
              item: previous!,
              size: sideSize,
              offset: Offset(previousX, -size * 0.015 * (1 - previousProgress)),
              angle: _cascadeAngle,
              progress: previousProgress,
              onTap: onPrevious,
            ),
          if (next != null)
            _SideArtwork(
              item: next!,
              size: sideSize,
              offset: Offset(nextX, size * 0.015 * (1 - nextProgress)),
              angle: -_cascadeAngle,
              progress: nextProgress,
              onTap: onNext,
            ),
          Transform.translate(
            offset: Offset(drag, 0),
            child: Opacity(
              opacity: currentOpacity,
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0012)
                  ..rotateY(currentAngle)
                  ..scaleByDouble(
                    1 - 0.03 * dragNorm,
                    1 - 0.03 * dragNorm,
                    1,
                    1,
                  ),
                child: _CurrentArtwork(
                  item: current,
                  size: size,
                  loading: loading,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SideArtwork extends StatelessWidget {
  final MediaItem item;
  final double size;
  final Offset offset;
  final double angle;
  final double progress;
  final VoidCallback? onTap;

  const _SideArtwork({
    required this.item,
    required this.size,
    required this.offset,
    required this.angle,
    required this.progress,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final prominence = progress.clamp(0.0, 1.0);
    final scale = 1 + (1 / _cascadeSideFactor - 1) * prominence;
    final blurSigma = 2.2 * (1 - prominence);
    final effectiveAngle = angle * (1 - prominence);
    final glassAlpha = 1 - prominence;
    final artZoom = 1.18 - 0.18 * prominence;

    final artwork = Transform.scale(
      scale: artZoom,
      child: Artwork(
        url: item.artUri?.toString(),
        size: size,
        radius: 14,
        iconSize: 42,
      ),
    );

    return Transform.translate(
      offset: offset,
      child: Transform.scale(
        scale: scale,
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0014)
            ..rotateY(effectiveAngle),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.5),
                    blurRadius: 24,
                    offset: const Offset(0, 12),
                  ),
                  BoxShadow(
                    color: primary.withValues(alpha: 0.16 + 0.14 * prominence),
                    blurRadius: 28,
                    spreadRadius: -6,
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (blurSigma > 0.05)
                      ImageFiltered(
                        imageFilter: ui.ImageFilter.blur(
                          sigmaX: blurSigma,
                          sigmaY: blurSigma,
                          tileMode: ui.TileMode.clamp,
                        ),
                        child: artwork,
                      )
                    else
                      artwork,
                    if (glassAlpha > 0.01)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Colors.white.withValues(alpha: 0.30 * glassAlpha),
                              Colors.white.withValues(alpha: 0.07 * glassAlpha),
                              Colors.black.withValues(alpha: 0.32 * glassAlpha),
                            ],
                            stops: const [0.0, 0.45, 1.0],
                          ),
                        ),
                      ),
                    if (glassAlpha > 0.01)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Colors.white.withValues(
                              alpha: 0.32 * glassAlpha,
                            ),
                            width: 1.2,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CurrentArtwork extends StatelessWidget {
  final MediaItem item;
  final double size;
  final bool loading;

  const _CurrentArtwork({
    required this.item,
    required this.size,
    required this.loading,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: 36,
            offset: const Offset(0, 18),
          ),
          BoxShadow(
            color: primary.withValues(alpha: 0.24),
            blurRadius: 48,
            spreadRadius: -8,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Artwork(
              url: item.artUri?.toString(),
              size: size,
              radius: 16,
              iconSize: math.max(56, size * 0.32),
            ),
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                  ),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white.withValues(alpha: 0.12),
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.18),
                    ],
                    stops: const [0.0, 0.35, 1.0],
                  ),
                ),
              ),
            ),
            if (loading)
              Container(
                color: Colors.black.withValues(alpha: 0.38),
                child: const Center(
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SingleArtwork extends StatelessWidget {
  final MediaItem item;
  final double size;
  final double dragX;
  final bool loading;

  const _SingleArtwork({
    required this.item,
    required this.size,
    required this.dragX,
    required this.loading,
  });

  @override
  Widget build(BuildContext context) {
    final dragNorm = (dragX.abs() / 160).clamp(0.0, 1.0);
    final angle = (dragX / 160).clamp(-1.0, 1.0) * -0.08;
    return SizedBox(
      height: size * 1.04,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: Transform.translate(
          key: ValueKey('single-${item.id}'),
          offset: Offset(dragX, 0),
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateY(angle)
              ..scaleByDouble(1 - 0.03 * dragNorm, 1 - 0.03 * dragNorm, 1, 1),
            child: _CurrentArtwork(item: item, size: size, loading: loading),
          ),
        ),
      ),
    );
  }
}

class _VinylArtwork extends StatefulWidget {
  final MediaItem item;
  final double size;
  final double dragX;
  final bool loading;
  final bool playing;

  const _VinylArtwork({
    required this.item,
    required this.size,
    required this.dragX,
    required this.loading,
    required this.playing,
  });

  @override
  State<_VinylArtwork> createState() => _VinylArtworkState();
}

class _VinylArtworkState extends State<_VinylArtwork>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    );
    if (widget.playing) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant _VinylArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing != oldWidget.playing) {
      if (widget.playing) {
        _controller.repeat();
      } else {
        _controller.stop();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final dragNorm = (widget.dragX.abs() / 160).clamp(0.0, 1.0);
    final angle = (widget.dragX / 160).clamp(-1.0, 1.0) * -0.08;
    final discSize = size * 0.96;
    final artSize = discSize * 0.56;

    return SizedBox(
      height: size * 1.04,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: Transform.translate(
          key: ValueKey('vinyl-${widget.item.id}'),
          offset: Offset(widget.dragX, 0),
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateY(angle)
              ..scaleByDouble(1 - 0.03 * dragNorm, 1 - 0.03 * dragNorm, 1, 1),
            child: SizedBox(
              width: size,
              height: size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AnimatedBuilder(
                    animation: _controller,
                    builder: (context, child) => Transform.rotate(
                      angle: _controller.value * math.pi * 2,
                      child: child,
                    ),
                    child: RepaintBoundary(
                      child: _VinylDisc(
                        discSize: discSize,
                        artSize: artSize,
                        artUri: widget.item.artUri?.toString(),
                      ),
                    ),
                  ),
                  if (widget.loading)
                    Container(
                      width: discSize,
                      height: discSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.black.withValues(alpha: 0.38),
                      ),
                      child: const Center(
                        child: SizedBox(
                          width: 34,
                          height: 34,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VinylDisc extends StatelessWidget {
  final double discSize;
  final double artSize;
  final String? artUri;

  const _VinylDisc({
    required this.discSize,
    required this.artSize,
    required this.artUri,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: discSize,
      height: discSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const SweepGradient(
          colors: [
            Color(0xFF1A1A1A),
            Color(0xFF3A3A3A),
            Color(0xFF111111),
            Color(0xFF3A3A3A),
            Color(0xFF1A1A1A),
            Color(0xFF333333),
            Color(0xFF111111),
            Color(0xFF3A3A3A),
            Color(0xFF1A1A1A),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: 30,
            offset: const Offset(0, 16),
          ),
          BoxShadow(
            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.18),
            blurRadius: 36,
            spreadRadius: -8,
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(discSize),
            painter: const _VinylGroovesPainter(),
          ),
          Container(
            width: artSize,
            height: artSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.18),
                width: 2,
              ),
            ),
            child: ClipOval(
              child: Artwork(
                url: artUri,
                size: artSize,
                radius: artSize / 2,
                iconSize: artSize * 0.32,
              ),
            ),
          ),
          Container(
            width: discSize * 0.07,
            height: discSize * 0.07,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF0A0A0A),
              border: Border.all(color: Colors.white24, width: 1),
            ),
          ),
        ],
      ),
    );
  }
}

class _VinylGroovesPainter extends CustomPainter {
  const _VinylGroovesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final maxR = size.width / 2 - 4;
    final minR = size.width * 0.30;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6;
    for (double r = minR; r < maxR; r += 4.5) {
      final t = (r - minR) / (maxR - minR);
      paint.color = Colors.white.withValues(alpha: 0.04 + 0.03 * (1 - t));
      canvas.drawCircle(center, r, paint);
    }
    paint
      ..strokeWidth = 1.2
      ..color = Colors.white.withValues(alpha: 0.10);
    canvas.drawCircle(center, maxR, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ProgressBar extends StatelessWidget {
  final Duration position;
  final Duration duration;
  final double? dragValueMs;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  const _ProgressBar({
    required this.position,
    required this.duration,
    required this.dragValueMs,
    required this.onChanged,
    required this.onChangeEnd,
  });

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final maxMs = duration.inMilliseconds.toDouble();
    final valueMs = (dragValueMs ?? position.inMilliseconds.toDouble()).clamp(
      0.0,
      maxMs > 0 ? maxMs : 1.0,
    );
    final shownPosition = Duration(milliseconds: valueMs.round());

    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            activeTrackColor: Colors.white,
            inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
            thumbColor: Colors.white,
            overlayColor: Colors.white.withValues(alpha: 0.12),
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
            trackShape: const RoundedRectSliderTrackShape(),
          ),
          child: Slider(
            value: valueMs,
            max: maxMs > 0 ? maxMs : 1.0,
            onChanged: maxMs > 0 ? onChanged : null,
            onChangeEnd: maxMs > 0 ? onChangeEnd : null,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _fmt(shownPosition),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: Colors.white54,
                ),
              ),
              Text(
                _fmt(duration),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: Colors.white54,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PlayerControls extends StatelessWidget {
  final bool playing;
  final bool loading;
  final bool shuffleEnabled;
  final AudioServiceRepeatMode repeatMode;
  final VoidCallback onToggleShuffle;
  final VoidCallback onCycleRepeat;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onPlayPause;

  const _PlayerControls({
    required this.playing,
    required this.loading,
    required this.shuffleEnabled,
    required this.repeatMode,
    required this.onToggleShuffle,
    required this.onCycleRepeat,
    required this.onPrevious,
    required this.onNext,
    required this.onPlayPause,
  });

  String get _repeatTooltip => switch (repeatMode) {
    AudioServiceRepeatMode.none => 'Repeat off',
    AudioServiceRepeatMode.all => 'Repeat all',
    AudioServiceRepeatMode.one => 'Repeat one',
    AudioServiceRepeatMode.group => 'Repeat all',
  };

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _ModeButton(
          icon: LucideIcons.shuffle,
          tooltip: shuffleEnabled ? 'Shuffle on' : 'Shuffle off',
          active: shuffleEnabled,
          onTap: onToggleShuffle,
        ),
        const SizedBox(width: 2),
        _TransportButton(
          icon: LucideIcons.skipBack,
          tooltip: 'Previous',
          onTap: onPrevious,
        ),
        const SizedBox(width: 8),
        Container(
          width: 74,
          height: 74,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.08),
          ),
          child: Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: loading ? null : onPlayPause,
              child: Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  transitionBuilder: (child, animation) => ScaleTransition(
                    scale: animation,
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: loading
                      ? const SizedBox(
                          key: ValueKey('loading'),
                          width: 30,
                          height: 30,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: _playPauseAccent,
                          ),
                        )
                      : Icon(
                          playing ? LucideIcons.pause : LucideIcons.play,
                          key: ValueKey(playing),
                          color: _playPauseAccent,
                          size: 42,
                        ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        _TransportButton(
          icon: LucideIcons.skipForward,
          tooltip: 'Next',
          onTap: onNext,
        ),
        const SizedBox(width: 2),
        _ModeButton(
          icon: repeatMode == AudioServiceRepeatMode.one
              ? LucideIcons.repeat1
              : LucideIcons.repeat,
          tooltip: _repeatTooltip,
          active: repeatMode != AudioServiceRepeatMode.none,
          onTap: onCycleRepeat,
        ),
      ],
    );
  }
}

class _ModeButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;

  const _ModeButton({
    required this.icon,
    required this.tooltip,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(
              icon,
              size: 22,
              color: active ? Colors.white : Colors.white54,
            ),
          ),
        ),
      ),
    );
  }
}

const Color _playPauseAccent = Colors.white;

class _TransportButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _TransportButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.07),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: IconButton(
        iconSize: 34,
        tooltip: tooltip,
        icon: Icon(icon),
        color: Colors.white,
        onPressed: onTap,
      ),
    );
  }
}

class _PlayerActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _PlayerActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: Colors.white.withValues(alpha: 0.9)),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayerMessage extends StatelessWidget {
  final IconData icon;
  final String text;

  const _PlayerMessage({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.06),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Icon(icon, size: 38, color: Colors.white54),
          ),
          const SizedBox(height: 18),
          Text(
            text,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: Colors.white60,
            ),
          ),
        ],
      ),
    );
  }
}
