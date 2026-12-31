import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:darttubefix/darttubefix.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../models/music_models.dart';
import 'library_store.dart';
import 'music_repository.dart';
import 'settings_store.dart';

class _AudioStreamInfo {
  final String url;
  final Map<String, String> headers;
  final String client;

  const _AudioStreamInfo({
    required this.url,
    required this.headers,
    required this.client,
  });
}

const _extractClients = [

  'ANDROID_MUSIC',
  'IOS_MUSIC',
  'IOS',
  'ANDROID_VR',
  'TVHTML5_SIMPLY_EMBEDDED_PLAYER',
  'WEB_MUSIC',
  'ANDROID_TESTSUITE',
  'VISION_OS',
];

const _clientUserAgents = {
  'ANDROID_MUSIC':
      'com.google.android.apps.youtube.music/7.28.3 (Linux; U; Android 11) gzip',
  'IOS_MUSIC':
      'com.google.ios.youtubemusic/7.28.0 (iPhone16,2; U; CPU iOS 18_1_0 like Mac OS X;)',
  'IOS':
      'com.google.ios.youtube/19.46.0 (iPhone16,2; U; CPU iOS 18_1_0 like Mac OS X;)',
  'ANDROID_VR':
      'com.google.android.apps.youtube.vr.oculus/1.61.0 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
  'TVHTML5_SIMPLY_EMBEDDED_PLAYER': 'Mozilla/5.0 (Linux; U; Android 12; rv:96.0) Gecko/96.0 Firefox/96.0',
  'WEB_MUSIC': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
  'ANDROID_TESTSUITE': 'com.google.android.youtube/',
  'VISION_OS':
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
};

enum PlayerThumbnailMode { single, stacked, vinyl }

class _CachedAudio {
  final _AudioStreamInfo info;
  final DateTime validUntil;

  const _CachedAudio(this.info, this.validUntil);

  bool get isValid => DateTime.now().isBefore(validUntil);
}

class MusicAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  final AndroidEqualizer equalizer = AndroidEqualizer();
  late final AudioPlayer _player;
  final MusicRepository _repo = MusicRepository();
  final SettingsStore _settingsStore = SettingsStore();
  final LibraryStore _libraryStore = LibraryStore.instance;
  bool _settingsLoaded = false;
  Timer? _settingsSaveTimer;

  final Map<String, _CachedAudio> _audioCache = {};
  final Map<String, Future<_AudioStreamInfo?>> _extractInFlight = {};

  final ValueNotifier<List<Song>> relatedNotifier = ValueNotifier<List<Song>>(
    const [],
  );
  final ValueNotifier<bool> relatedLoadingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> shuffleNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<AudioServiceRepeatMode> repeatNotifier =
      ValueNotifier<AudioServiceRepeatMode>(AudioServiceRepeatMode.none);
  final ValueNotifier<PlayerThumbnailMode> thumbnailModeNotifier =
      ValueNotifier<PlayerThumbnailMode>(PlayerThumbnailMode.single);

  List<MediaItem>? _shuffleBackupUpcoming;

  int _loadGeneration = 0;
  bool _isLoading = false;
  int _errorRetryGeneration = -1;

  MusicAudioHandler() {
    _player = AudioPlayer(
      useProxyForRequestHeaders: false,
      audioPipeline: AudioPipeline(
        androidAudioEffects: [equalizer],
      ),
    );
    _player.playbackEventStream.listen(
      (event) {
        playbackState.add(_transformEvent(event));
      },
      onError: (Object e, StackTrace st) {
        debugPrint('PLAYER STREAM ERROR: $e');
        _onPlaybackError();
      },
    );
    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        _handleTrackCompleted();
      }
    });
    _player.durationStream.listen((duration) {
      if (duration != null && duration > Duration.zero) {
        _updateCurrentDuration(duration);
      }
    });
    playbackState.add(_buildPlaybackState());
  }

  PlaybackState _transformEvent(PlaybackEvent event) => _buildPlaybackState();

  PlaybackState _buildPlaybackState() {
    final processing = _isLoading
        ? AudioProcessingState.loading
        : <ProcessingState, AudioProcessingState>{
            ProcessingState.idle: AudioProcessingState.idle,
            ProcessingState.loading: AudioProcessingState.loading,
            ProcessingState.buffering: AudioProcessingState.buffering,
            ProcessingState.ready: AudioProcessingState.ready,
            ProcessingState.completed: AudioProcessingState.completed,
          }[_player.processingState]!;
    final playing = _player.playing && !_isLoading;

    return PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        playing ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.skipToNext,
        MediaAction.skipToPrevious,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: processing,
      playing: playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: _currentQueueIndex(),
      repeatMode: repeatNotifier.value,
      shuffleMode: shuffleNotifier.value
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none,
    );
  }

  void _emitState() {
    playbackState.add(_buildPlaybackState());
  }

  void _setLoading(bool value) {
    if (_isLoading == value) return;
    _isLoading = value;
    _emitState();
  }

  int _currentQueueIndex() {
    final current = mediaItem.value;
    final items = queue.value;
    if (current == null || items.isEmpty) return 0;
    final index = items.indexWhere((item) => item.id == current.id);
    return index < 0 ? 0 : index;
  }

  void _updateCurrentDuration(Duration duration) {
    final current = mediaItem.value;
    if (current == null) return;
    if (current.duration == duration) return;

    final updated = current.copyWith(duration: duration);
    mediaItem.add(updated);

    final items = List<MediaItem>.from(queue.value);
    final index = items.indexWhere((item) => item.id == current.id);
    if (index >= 0 && items[index].duration != duration) {
      items[index] = items[index].copyWith(duration: duration);
      queue.add(items);
    }
  }

  MediaItem _toMediaItem(Song song) {
    return MediaItem(
      id: song.id,
      title: song.title,
      artist: song.artist.isEmpty ? null : song.artist,
      duration: song.duration,
      artUri: song.artUri,
    );
  }

  Song _toSong(MediaItem item) {
    return Song(
      id: item.id,
      title: item.title,
      artist: item.artist ?? '',
      thumbnailUrl: item.artUri?.toString(),
      duration: item.duration,
    );
  }

  Map<String, dynamic> _settingsToJson() {
    return {
      'thumbnailMode': thumbnailModeNotifier.value.name,
      'eqEnabled': eqEnabled.value,
      'eqGains': eqGains.value,
      'eqPresetName': eqPresetName.value,
    };
  }

  void _scheduleSettingsSave() {
    if (!_settingsLoaded) return;
    _settingsSaveTimer?.cancel();
    _settingsSaveTimer = Timer(const Duration(milliseconds: 400), () {
      unawaited(_settingsStore.save(_settingsToJson()));
    });
  }

  Future<void> loadSavedSettings() async {
    final data = await _settingsStore.load();
    final modeName = data['thumbnailMode'];
    if (modeName is String) {
      thumbnailModeNotifier.value = PlayerThumbnailMode.values.firstWhere(
        (m) => m.name == modeName,
        orElse: () => PlayerThumbnailMode.single,
      );
    }

    final enabled = data['eqEnabled'];
    if (enabled is bool) eqEnabled.value = enabled;

    final gains = data['eqGains'];
    if (gains is List) {
      final parsed = gains
          .map((e) => (e is num) ? e.toDouble() : 0.0)
          .toList(growable: false);
      if (parsed.length == eqBandFreqs.length) {
        eqGains.value = List<double>.from(parsed);
      }
    }

    final preset = data['eqPresetName'];
    if (preset is String &&
        (preset == 'Custom' || eqPresets.containsKey(preset))) {
      eqPresetName.value = preset;
    }

    _settingsLoaded = true;
  }

  Future<void> applySavedAudioEffects() async {
    if (!_settingsLoaded) return;
    try {
      if (eqEnabled.value) {
        await equalizer.setEnabled(true);
        await applyAllEqGains();
      }
    } catch (e) {
      debugPrint('APPLY SAVED AUDIO SETTINGS ERROR: $e');
    }
  }

  void setThumbnailMode(PlayerThumbnailMode mode) {
    thumbnailModeNotifier.value = mode;
    _scheduleSettingsSave();
  }

  Future<bool> playSong(
    Song song, {
    List<Song>? queue,
    int startIndex = 0,
    bool loadRelated = true,
  }) async {
    if (song.id.isEmpty) return false;

    if (_player.playing) unawaited(_player.pause());
    final generation = ++_loadGeneration;

    final List<Song> songs;
    final int index;
    final bool appendRelated;

    if (queue != null && queue.isNotEmpty) {
      songs = List<Song>.from(queue);
      var targetIndex = startIndex.clamp(0, songs.length - 1);
      if (songs[targetIndex].id != song.id) {
        final found = songs.indexWhere((s) => s.id == song.id);
        if (found >= 0) {
          targetIndex = found;
        } else {
          songs.insert(0, song);
          targetIndex = 0;
        }
      }
      index = targetIndex;
      appendRelated = false;
    } else {

      songs = <Song>[song];
      index = 0;
      appendRelated = true;
    }

    final items = songs.map(_toMediaItem).toList();
    if (queue != null && queue.isNotEmpty) {
      if (shuffleNotifier.value && index + 2 < items.length) {
        _shuffleBackupUpcoming = items.sublist(index + 1);
        final upcoming = items.sublist(index + 1)..shuffle();
        items.replaceRange(index + 1, items.length, upcoming);
      } else {
        _shuffleBackupUpcoming = null;
      }
    } else {

      _shuffleBackupUpcoming = null;
    }
    queueTitle.add('PodPlay');
    this.queue.add(items);
    mediaItem.add(items[index]);
    _prefetchAdjacent();

    relatedNotifier.value = const [];
    relatedLoadingNotifier.value = false;
    _setLoading(true);

    if (loadRelated) {
      unawaited(
        _loadRelatedFor(song, generation, appendToQueue: appendRelated),
      );
    }

    final ok = await _playCurrentSource(song, generation);
    if (!ok) return false;
    if (generation != _loadGeneration) return true;

    _prefetchNext();
    return true;
  }

  Future<bool> _playCurrentSource(Song song, int generation) async {
    final triedClients = <String>{};
    final triedUrls = <String>{};

    for (var attempt = 0; attempt < _extractClients.length; attempt++) {
      if (generation != _loadGeneration) return false;

      final _AudioStreamInfo? info;
      if (attempt == 0) {
        info = await _getAudioInfo(song.id);
      } else {
        info = await _extractAudioInfo(
          song.id,
          skipClients: triedClients,
          skipUrls: triedUrls,
        );
      }
      if (generation != _loadGeneration) return false;
      if (info == null) break;

      triedClients.add(info.client);
      triedUrls.add(info.url);

      try {
        final duration = await _player.setUrl(
          info.url,
          headers: info.headers,
          preload: true,
        );
        if (generation != _loadGeneration) return false;

        if (duration != null && duration > Duration.zero) {
          _updateCurrentDuration(duration);
        }
        _cacheAudio(song.id, info);
        _setLoading(false);
        unawaited(_libraryStore.recordPlayed(song));
        _startPlayback();
        return true;
      } catch (e) {
        debugPrint('PLAYBACK ERROR for ${song.id} (client ${info.client}): $e');
        _audioCache.remove(song.id);
        _extractInFlight.remove(song.id);
        try {
          await _player.stop();
        } catch (_) {}
      }
    }

    debugPrint('PLAYBACK FAILED: exhausted stream sources for ${song.id}');
    _setLoading(false);
    return false;
  }

  void _startPlayback() {
    unawaited(
      _player.play().then<void>(
        (_) {},
        onError: (Object e, StackTrace st) {
          debugPrint('PLAY ERROR: $e');
        },
      ),
    );
  }

  Future<_AudioStreamInfo?> _getAudioInfo(String videoId) {
    final cached = _audioCache[videoId];
    if (cached != null && cached.isValid) {
      return Future.value(cached.info);
    }

    final inFlight = _extractInFlight[videoId];
    if (inFlight != null) return inFlight;

    final future = _extractAudioInfo(videoId);
    _extractInFlight[videoId] = future;
    unawaited(
      future.whenComplete(() {
        if (identical(_extractInFlight[videoId], future)) {
          _extractInFlight.remove(videoId);
        }
      }),
    );
    return future;
  }

  Future<_AudioStreamInfo?> _extractAudioInfo(
    String videoId, {
    Set<String> skipClients = const {},
    Set<String> skipUrls = const {},
  }) async {
    for (final client in _extractClients) {
      if (skipClients.contains(client)) continue;
      try {
        final yt = YouTube(
          'https://www.youtube.com/watch?v=$videoId',
          client: client,
        );
        final streams = await yt.streams.timeout(const Duration(seconds: 30));

        final audio =
            streams.getAudioOnly(subtype: 'mp4') ??
            streams.getAudioOnly(subtype: 'webm') ??
            streams.bestAudio ??
            streams.audioOnly.first ??
            streams.first;
        if (audio == null || audio.url.isEmpty) continue;
        if (skipUrls.contains(audio.url)) continue;

        final actualClient = yt.client;
        if (skipClients.contains(actualClient)) continue;

        final headers = <String, String>{
          'Accept': '*/*',
          'User-Agent':
              _clientUserAgents[actualClient] ??
              audio.httpHeaders['User-Agent'] ??
              'Mozilla/5.0',
        };
        final info = _AudioStreamInfo(
          url: audio.url,
          headers: headers,
          client: actualClient,
        );
        _cacheAudio(videoId, info);
        debugPrint(
          'EXTRACT OK ($actualClient): $videoId itag=${audio.itag} mime=${audio.mimeType}',
        );
        return info;
      } catch (e) {
        debugPrint('EXTRACT ERROR ($client) $videoId: $e');
      }
    }
    return null;
  }

  void _cacheAudio(String videoId, _AudioStreamInfo info) {
    if (_audioCache.length > 60) {
      _audioCache.removeWhere((_, cached) => !cached.isValid);
    }
    final expireParam = Uri.tryParse(info.url)?.queryParameters['expire'];
    final expireSeconds = expireParam != null
        ? int.tryParse(expireParam)
        : null;
    final validUntil = expireSeconds != null
        ? DateTime.fromMillisecondsSinceEpoch(
            expireSeconds * 1000,
          ).subtract(const Duration(minutes: 2))
        : DateTime.now().add(const Duration(minutes: 45));
    _audioCache[videoId] = _CachedAudio(info, validUntil);
  }

  void _prefetchNext() {
    _prefetchAdjacent();
  }

  void _prefetchAdjacent() {
    final items = queue.value;
    if (items.isEmpty) return;
    final currentIndex = _currentQueueIndex();
    for (final offset in const [-1, 1]) {
      final index = currentIndex + offset;
      if (index < 0 || index >= items.length) continue;
      final id = items[index].id;
      final cached = _audioCache[id];
      if (cached != null && cached.isValid) continue;
      unawaited(_getAudioInfo(id));
    }
  }

  Future<void> _loadRelatedFor(
    Song song,
    int generation, {
    required bool appendToQueue,
  }) async {
    relatedLoadingNotifier.value = true;
    final related = await _repo.getRelatedSongs(song.id);
    if (generation != _loadGeneration) return;

    relatedNotifier.value = related;
    relatedLoadingNotifier.value = false;

    if (appendToQueue && related.isNotEmpty) {
      final items = List<MediaItem>.from(queue.value);
      final existing = items.map((item) => item.id).toSet();
      for (final relatedSong in related) {
        if (existing.add(relatedSong.id)) {
          items.add(_toMediaItem(relatedSong));
        }
      }
      queue.add(items);
      _emitState();
      if (!_isLoading) _prefetchNext();
    }
  }

  void _onPlaybackError() {
    if (_isLoading) return;
    final current = mediaItem.value;
    if (current == null) return;
    if (_errorRetryGeneration == _loadGeneration) return;
    _errorRetryGeneration = _loadGeneration;

    debugPrint('Retrying playback after stream error: ${current.id}');
    _audioCache.remove(current.id);
    _extractInFlight.remove(current.id);
    final index = _currentQueueIndex();
    unawaited(skipToQueueItem(index));
  }

  void _handleTrackCompleted() {
    if (_isLoading) return;
    final items = queue.value;
    if (items.isEmpty) return;

    if (repeatNotifier.value == AudioServiceRepeatMode.one) {
      unawaited(_restartCurrentTrack());
      return;
    }

    final index = _currentQueueIndex();
    if (index + 1 < items.length) {
      unawaited(skipToQueueItem(index + 1));
    } else if (repeatNotifier.value == AudioServiceRepeatMode.all) {
      unawaited(skipToQueueItem(0));
    }
  }

  Future<void> _restartCurrentTrack() async {
    await _player.seek(Duration.zero);
    _startPlayback();
  }

  @override
  Future<void> play() async {
    if (_isLoading) return;
    _startPlayback();
  }

  @override
  Future<void> pause() async {
    if (_isLoading) return;
    await _player.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_isLoading) return;
    await _player.seek(position);
  }

  @override
  Future<void> skipToNext() async {
    final items = queue.value;
    if (items.isEmpty) return;
    final index = _currentQueueIndex();
    if (index + 1 < items.length) {
      await skipToQueueItem(index + 1);
    } else if (repeatNotifier.value == AudioServiceRepeatMode.all) {
      await skipToQueueItem(0);
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (_player.position > const Duration(seconds: 3)) {
      await _player.seek(Duration.zero);
      return;
    }
    await skipToPreviousTrack();
  }

  Future<void> skipToPreviousTrack() async {
    final items = queue.value;
    final index = _currentQueueIndex();
    if (index > 0) {
      await skipToQueueItem(index - 1);
    } else if (repeatNotifier.value == AudioServiceRepeatMode.all &&
        items.length > 1) {
      await skipToQueueItem(items.length - 1);
    } else {
      await _player.seek(Duration.zero);
    }
  }

  void toggleShuffle() {
    _applyShuffle(!shuffleNotifier.value);
  }

  void _applyShuffle(bool enabling) {
    final items = List<MediaItem>.from(queue.value);
    final currentIndex = _currentQueueIndex();

    if (enabling) {
      final upcoming = currentIndex + 1 < items.length
          ? items.sublist(currentIndex + 1)
          : <MediaItem>[];
      _shuffleBackupUpcoming = List<MediaItem>.from(upcoming);
      shuffleNotifier.value = true;
      if (upcoming.length > 1) {
        upcoming.shuffle();
        queue.add([...items.sublist(0, currentIndex + 1), ...upcoming]);
        _prefetchAdjacent();
      }
      _emitState();
      return;
    }

    final backup = _shuffleBackupUpcoming;
    _shuffleBackupUpcoming = null;
    shuffleNotifier.value = false;
    if (backup != null && items.isNotEmpty && currentIndex + 1 < items.length) {
      final prefix = items.sublist(0, currentIndex + 1);
      final remaining = items.sublist(currentIndex + 1);
      final restored = <MediaItem>[];
      for (final original in backup) {
        final match = remaining.indexWhere((item) => item.id == original.id);
        if (match >= 0) {
          restored.add(remaining.removeAt(match));
        }
      }
      restored.addAll(remaining);
      queue.add([...prefix, ...restored]);
      _prefetchAdjacent();
    }
    _emitState();
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final enabling = shuffleMode != AudioServiceShuffleMode.none;
    if (enabling == shuffleNotifier.value) return;
    _applyShuffle(enabling);
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    if (repeatNotifier.value == repeatMode) return;
    repeatNotifier.value = repeatMode;
    _emitState();
  }

  void cycleRepeatMode() {
    final next = switch (repeatNotifier.value) {
      AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
      AudioServiceRepeatMode.all => AudioServiceRepeatMode.one,
      _ => AudioServiceRepeatMode.none,
    };
    unawaited(setRepeatMode(next));
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    final items = List<MediaItem>.from(queue.value);
    if (index < 0 || index >= items.length) return;

    final target = items[index];
    final song = _toSong(target);
    if (_player.playing) unawaited(_player.pause());
    final generation = ++_loadGeneration;

    mediaItem.add(target);
    relatedNotifier.value = const [];
    relatedLoadingNotifier.value = false;
    _setLoading(true);
    _emitState();
    _prefetchAdjacent();

    unawaited(_loadRelatedFor(song, generation, appendToQueue: false));

    final ok = await _playCurrentSource(song, generation);
    if (!ok || generation != _loadGeneration) return;

    _prefetchNext();
  }

  @override
  Future<void> stop() async {
    _loadGeneration++;
    _setLoading(false);
    await _player.stop();
    await super.stop();
  }

  Future<void> stopAndClear() async {
    _loadGeneration++;
    _setLoading(false);
    await _player.stop();
    mediaItem.add(null);
    queue.add([]);
    _shuffleBackupUpcoming = null;
    relatedNotifier.value = const [];
    relatedLoadingNotifier.value = false;
    _emitState();
    await super.stop();
  }

  @override
  Future<void> onTaskRemoved() async {
    await stopAndClear();
  }

  @override
  Future<void> onNotificationDeleted() async {
    await stopAndClear();
  }

  void addToQueue(Song song) {
    if (song.id.isEmpty) return;
    final items = List<MediaItem>.from(queue.value)..add(_toMediaItem(song));
    queue.add(items);
    _emitState();
  }

  void playNext(Song song) {
    if (song.id.isEmpty) return;
    final items = List<MediaItem>.from(queue.value);
    final insertAt = items.isEmpty ? 0 : _currentQueueIndex() + 1;
    items.insert(insertAt.clamp(0, items.length), _toMediaItem(song));
    queue.add(items);
    _emitState();
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    final items = List<MediaItem>.from(queue.value);
    if (index < 0 || index >= items.length) return;
    if (index == _currentQueueIndex()) return;
    items.removeAt(index);
    queue.add(items);
    _emitState();
  }

  void reorderQueue(int oldIndex, int newIndex) {
    final items = List<MediaItem>.from(queue.value);
    final currentIndex = _currentQueueIndex();
    if (oldIndex <= currentIndex || oldIndex >= items.length) return;

    final target = newIndex.clamp(currentIndex + 1, items.length - 1);
    if (oldIndex == target) return;

    final item = items.removeAt(oldIndex);
    items.insert(target, item);
    _shuffleBackupUpcoming = null;
    queue.add(items);
    _emitState();
  }

  static const List<int> eqBandFreqs = [60, 230, 910, 3600, 14000];

  static const Map<String, List<double>> eqPresets = {
    'Flat': [0, 0, 0, 0, 0],
    'Pop': [-1, 2, 3, 2, -1],
    'Rock': [4, 2, -1, 2, 4],
    'Jazz': [3, 1, 0, 1, 3],
    'Classical': [3, 2, -1, 2, 3],
    'Hip Hop': [5, 3, 0, 1, 3],
    'Vocal': [-2, -1, 2, 4, 1],
    'Bass': [6, 4, 0, 0, 0],
    'Treble': [0, 0, 0, 3, 5],
  };

  final ValueNotifier<bool> eqEnabled = ValueNotifier<bool>(false);
  final ValueNotifier<List<double>> eqGains =
      ValueNotifier<List<double>>(
        List<double>.filled(eqBandFreqs.length, 0.0),
      );
  final ValueNotifier<String> eqPresetName = ValueNotifier<String>('Flat');
  AndroidEqualizerParameters? _eqParams;

  Future<AndroidEqualizerParameters?> getEqParams() async {
    try {
      _eqParams ??= await equalizer.parameters;
      return _eqParams;
    } catch (e) {
      debugPrint('EQ PARAMS ERROR: $e');
      return null;
    }
  }

  double _clampGain(AndroidEqualizerParameters? params, double value) {
    if (params == null) return value.clamp(-10.0, 10.0);
    return value.clamp(params.minDecibels, params.maxDecibels);
  }

  AndroidEqualizerBand? _bandForUiIndex(
    AndroidEqualizerParameters params,
    int uiIndex,
  ) {
    if (params.bands.isEmpty) return null;
    final target = eqBandFreqs[uiIndex].toDouble();
    AndroidEqualizerBand best = params.bands.first;
    var bestDist = (best.centerFrequency - target).abs();
    for (final band in params.bands) {
      final dist = (band.centerFrequency - target).abs();
      if (dist < bestDist) {
        bestDist = dist;
        best = band;
      }
    }
    return best;
  }

  Future<void> _applyGainToDevice(
    int uiIndex,
    double gain, {
    AndroidEqualizerParameters? params,
  }) async {
    final p = params ?? _eqParams ?? await getEqParams();
    if (p == null) return;
    final band = _bandForUiIndex(p, uiIndex);
    if (band == null) return;
    try {
      await band.setGain(_clampGain(p, gain));
    } catch (e) {
      debugPrint('EQ BAND SET ERROR: $e');
    }
  }

  Future<void> applyAllEqGains() async {
    final params = _eqParams ?? await getEqParams();
    if (params == null) return;
    final gains = eqGains.value;
    for (var i = 0; i < gains.length && i < eqBandFreqs.length; i++) {
      await _applyGainToDevice(i, gains[i], params: params);
    }
  }

  Future<void> setEqEnabled(bool enabled) async {
    eqEnabled.value = enabled;
    try {
      await equalizer.setEnabled(enabled);
      if (enabled) {
        await applyAllEqGains();
      }
    } catch (e) {
      debugPrint('EQ ENABLE ERROR: $e');
    }
    _scheduleSettingsSave();
  }

  Future<void> setEqBandGain(int index, double value) async {
    final next = List<double>.from(eqGains.value);
    next[index] = value;
    eqGains.value = next;
    eqPresetName.value = 'Custom';
    if (eqEnabled.value) {
      await _applyGainToDevice(index, value);
    }
    _scheduleSettingsSave();
  }

  Future<void> applyEqPreset(String name) async {
    final preset = eqPresets[name];
    if (preset == null) return;
    eqPresetName.value = name;
    eqGains.value = List<double>.from(preset);
    if (!eqEnabled.value) {
      await setEqEnabled(true);
    } else {
      await applyAllEqGains();
    }
    _scheduleSettingsSave();
  }
}
