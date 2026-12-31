import 'package:dart_ytmusic_api/yt_music.dart';
import 'package:dart_ytmusic_api/types.dart' hide HomeSection;
import 'package:flutter/foundation.dart';
import '../models/music_models.dart';

class MusicRepository {
  static final MusicRepository _instance = MusicRepository._();
  factory MusicRepository() => _instance;
  MusicRepository._();

  final YTMusic _ytmusic = YTMusic();
  Future<void>? _initFuture;
  List<HomeSection>? _homeCache;

  Future<void> _ensureInit() async {
    if (_ytmusic.hasInitialized) return;
    _initFuture ??= _ytmusic.initialize().then((_) {}).catchError((Object e) {
      _initFuture = null;
      throw e;
    });
    await _initFuture;
  }

  Future<List<String>> getSuggestions(String query) async {
    if (query.trim().isEmpty) return [];
    try {
      await _ensureInit();
      return await _ytmusic.getSearchSuggestions(query);
    } catch (e) {
      debugPrint('SUGGESTIONS ERROR: $e');
      return [];
    }
  }

  Future<List<Song>> searchSongs(String query) async {
    if (query.trim().isEmpty) return [];
    try {
      await _ensureInit();
      final results = await _ytmusic.searchSongs(query);
      return results
          .where((s) => s.videoId.isNotEmpty && s.name.isNotEmpty)
          .map(_songFromDetailed)
          .toList();
    } catch (e) {
      debugPrint('SEARCH ERROR: $e');
      return [];
    }
  }

  Future<List<SearchAlbum>> searchAlbums(String query) async {
    if (query.trim().isEmpty) return [];
    try {
      await _ensureInit();
      final results = await _ytmusic.searchAlbums(query);
      final seen = <String>{};
      final albums = <SearchAlbum>[];
      for (final album in results) {
        final id = album.albumId.isNotEmpty ? album.albumId : album.playlistId;
        if (id.isEmpty || album.name.trim().isEmpty) continue;
        if (!seen.add(id)) continue;
        albums.add(
          SearchAlbum(
            id: id,
            title: album.name.trim(),
            artist: album.artist.name.trim(),
            year: album.year,
            thumbnailUrl: _bestThumbFromObjects(album.thumbnails),
          ),
        );
      }
      return albums;
    } catch (e) {
      debugPrint('ALBUM SEARCH ERROR: $e');
      return [];
    }
  }

  Future<SearchResults> searchAll(String query) async {
    if (query.trim().isEmpty) return const SearchResults();
    final songsFuture = searchSongs(query);
    final albumsFuture = searchAlbums(query);
    final songs = await songsFuture;
    final albums = await albumsFuture;
    return SearchResults(songs: songs, albums: albums);
  }

  Song _songFromDetailed(SongDetailed s) {
    return Song(
      id: s.videoId,
      title: s.name,
      artist: s.artist.name,
      thumbnailUrl: _bestThumbFromObjects(s.thumbnails),
      duration: (s.duration != null && s.duration! > 0)
          ? Duration(seconds: s.duration!)
          : null,
    );
  }

  Future<List<HomeSection>> getHomeSections({bool refresh = false}) async {
    if (!refresh && _homeCache != null) return _homeCache!;
    try {
      await _ensureInit();

      final sections = <HomeSection>[];
      final first = await _ytmusic.constructRequest(
        'browse',
        body: {'browseId': 'FEmusic_home'},
      );
      _appendHomeSections(first, sections);
      String? token = _homeNextToken(first);
      int page = 0;
      while (token != null && page < 8) {
        page++;
        final data = await _ytmusic.constructRequest(
          'browse',
          query: {'continuation': token},
        );
        _appendHomeSections(data, sections);
        token = _homeNextToken(data);
      }

      final mergedItems = <String, List<HomeCard>>{};
      final order = <String>[];
      for (final section in sections) {
        if (!mergedItems.containsKey(section.title)) {
          mergedItems[section.title] = [];
          order.add(section.title);
        }
        final target = mergedItems[section.title]!;
        final seen = target
            .map((c) => '${c.type.name}:${c.song?.id ?? c.browseId}')
            .toSet();
        for (final item in section.items) {
          final key = '${item.type.name}:${item.song?.id ?? item.browseId}';
          if (seen.add(key)) target.add(item);
        }
      }

      final result = order
          .map((t) => HomeSection(title: t, items: mergedItems[t]!))
          .where((s) => s.items.isNotEmpty)
          .toList();
      if (result.isNotEmpty) _homeCache = result;
      return result;
    } catch (e) {
      debugPrint('HOME LOAD ERROR: $e');
      return _homeCache ?? [];
    }
  }

  void _appendHomeSections(dynamic response, List<HomeSection> out) {
    for (final raw in _homeSectionContainers(response)) {
      final wrapper = _map(raw);
      if (wrapper == null) continue;
      final shelf =
          _map(wrapper['musicCarouselShelfRenderer']) ??
          _map(wrapper['musicShelfRenderer']);
      if (shelf == null) continue;

      final title =
          _runsText(
            _dig(shelf, [
              'header',
              'musicCarouselShelfBasicHeaderRenderer',
              'title',
            ]),
          ) ??
          _runsText(_dig(shelf, ['header', 'musicHeaderRenderer', 'title'])) ??
          _runsText(_dig(shelf, ['header', 'title'])) ??
          _runsText(shelf['title']) ??
          '';
      final items = <HomeCard>[];
      for (final item in _list(shelf['contents'])) {
        final card = _parseHomeItem(item);
        if (card != null) items.add(card);
      }
      if (items.isNotEmpty) {
        out.add(
          HomeSection(
            title: title.isEmpty ? 'Recommended' : title,
            items: items,
          ),
        );
      }
    }
  }

  List<dynamic> _homeSectionContainers(dynamic response) {
    final continuation = _dig(response, [
      'continuationContents',
      'sectionListContinuation',
      'contents',
    ]);
    if (continuation is List) return continuation;

    final sections = _dig(response, [
      'contents',
      'singleColumnBrowseResultsRenderer',
      'tabs',
      0,
      'tabRenderer',
      'content',
      'sectionListRenderer',
      'contents',
    ]);
    if (sections is List) return sections;
    return const [];
  }

  String? _homeNextToken(dynamic response) {
    final cont1 = _dig(response, [
      'continuationContents',
      'sectionListContinuation',
      'continuations',
      0,
      'nextContinuationData',
      'continuation',
    ]);
    if (cont1 is String && cont1.isNotEmpty) return cont1;
    final cont2 = _dig(response, [
      'contents',
      'singleColumnBrowseResultsRenderer',
      'tabs',
      0,
      'tabRenderer',
      'content',
      'sectionListRenderer',
      'continuations',
      0,
      'nextContinuationData',
      'continuation',
    ]);
    if (cont2 is String && cont2.isNotEmpty) return cont2;
    return null;
  }

  HomeCard? _parseHomeItem(dynamic raw) {
    final wrapper = _map(raw);
    if (wrapper == null) return null;

    final twoRow = _map(wrapper['musicTwoRowItemRenderer']);
    if (twoRow != null) return _parseTwoRowItem(twoRow);

    final responsive = _map(wrapper['musicResponsiveListItemRenderer']);
    if (responsive != null) {
      final song = _parseResponsiveSong(responsive);
      if (song == null) return null;
      return HomeCard(
        type: HomeCardType.song,
        title: song.title,
        subtitle: song.artist,
        thumbnailUrl: song.thumbnailUrl,
        song: song,
      );
    }
    return null;
  }

  HomeCard? _parseTwoRowItem(Map<String, dynamic> node) {
    final title =
        _runsText(node['title']) ?? _runsText(node['headline']) ?? 'Unknown';
    final subtitle = _runsText(node['subtitle']) ?? '';
    final thumb =
        _bestThumbUrl(node['thumbnailRenderer']) ??
        _bestThumbUrl(node['thumbnail']);

    final nav =
        _map(node['navigationEndpoint']) ??
        _map(_dig(node, ['title', 'runs', 0, 'navigationEndpoint']));
    final browseId = _dig(nav, ['browseEndpoint', 'browseId']);
    final pageType = _dig(nav, [
      'browseEndpoint',
      'browseEndpointContextSupportedConfigs',
      'browseEndpointContextMusicConfig',
      'pageType',
    ]);
    final watchId =
        _dig(nav, ['watchEndpoint', 'videoId']) ??
        _dig(node, [
          'thumbnailOverlay',
          'musicItemThumbnailOverlayRenderer',
          'content',
          'musicPlayButtonRenderer',
          'playNavigationEndpoint',
          'watchEndpoint',
          'videoId',
        ]);

    if (browseId is String && browseId.isNotEmpty) {
      if (browseId.startsWith('UC') ||
          pageType == 'MUSIC_PAGE_TYPE_ARTIST' ||
          pageType == 'MUSIC_PAGE_TYPE_USER_CHANNEL') {
        return null;
      }
      final isAlbum =
          browseId.startsWith('MPRE') || pageType == 'MUSIC_PAGE_TYPE_ALBUM';
      return HomeCard(
        type: isAlbum ? HomeCardType.album : HomeCardType.playlist,
        title: title,
        subtitle: subtitle,
        thumbnailUrl: thumb,
        browseId: browseId,
      );
    }

    if (watchId is String && watchId.isNotEmpty) {
      final song = Song(
        id: watchId,
        title: title,
        artist: subtitle,
        thumbnailUrl: thumb,
      );
      return HomeCard(
        type: HomeCardType.song,
        title: title,
        subtitle: subtitle,
        thumbnailUrl: thumb,
        song: song,
      );
    }
    return null;
  }

  Song? _parseResponsiveSong(dynamic raw) {
    final node = _map(raw);
    if (node == null) return null;

    final columns = <String>[];
    for (final col in _list(node['flexColumns'])) {
      final text = _columnText(col);
      if (text != null && text.isNotEmpty) columns.add(text);
    }
    if (columns.isEmpty) return null;

    final title = columns.first;
    final videoId = _findPlayableVideoId(node);
    if (videoId == null || videoId.isEmpty) return null;

    String artist = columns.length > 1 ? columns[1] : '';
    if (artist.contains('•')) {
      artist = artist.split('•').first.trim();
    }
    if (RegExp(r'^\d{1,2}:\d{2}(:\d{2})?$').hasMatch(artist)) {
      artist = '';
    }

    Duration? duration;
    for (final col in _list(node['fixedColumns'])) {
      duration ??= _parseDurationText(_columnText(col));
    }
    if (duration == null) {
      for (final col in columns) {
        duration ??= _parseDurationText(col);
      }
    }

    return Song(
      id: videoId,
      title: title,
      artist: artist,
      thumbnailUrl: _bestThumbUrl(node),
      duration: duration,
    );
  }

  String? _findPlayableVideoId(Map<String, dynamic> node) {
    final direct = _dig(node, ['playlistItemData', 'videoId']);
    if (direct is String && direct.isNotEmpty) return direct;

    final overlay = _dig(node, [
      'overlay',
      'musicItemThumbnailOverlayRenderer',
      'content',
      'musicPlayButtonRenderer',
      'playNavigationEndpoint',
      'watchEndpoint',
      'videoId',
    ]);
    if (overlay is String && overlay.isNotEmpty) return overlay;

    final playNav = _dig(node, [
      'playNavigationEndpoint',
      'watchEndpoint',
      'videoId',
    ]);
    if (playNav is String && playNav.isNotEmpty) return playNav;

    for (final col in _list(node['flexColumns'])) {
      final runs = _list(
        _dig(col, [
          'musicResponsiveListItemFlexColumnRenderer',
          'text',
          'runs',
        ]),
      );
      for (final run in runs) {
        final vid = _dig(run, [
          'navigationEndpoint',
          'watchEndpoint',
          'videoId',
        ]);
        if (vid is String && vid.isNotEmpty) return vid;
      }
    }
    return _findFirstVideoIdDeep(node);
  }

  String? _findFirstVideoIdDeep(dynamic node, {int depth = 0}) {
    if (depth > 10) return null;
    if (node is Map) {
      final watch = _map(node['watchEndpoint']);
      if (watch != null) {
        final id = watch['videoId'];
        if (id is String && id.isNotEmpty) return id;
      }
      for (final entry in node.entries) {
        if (entry.key == 'menu' ||
            entry.key == 'trackingParams' ||
            entry.key == 'loggingContext') {
          continue;
        }
        final found = _findFirstVideoIdDeep(entry.value, depth: depth + 1);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final v in node) {
        final found = _findFirstVideoIdDeep(v, depth: depth + 1);
        if (found != null) return found;
      }
    }
    return null;
  }

  Future<MusicCollection> getCollection(
    String browseIdOrPlaylistId, {
    String? fallbackTitle,
    String? fallbackSubtitle,
    String? fallbackThumbnail,
  }) async {
    await _ensureInit();
    final browseId = _normalizeBrowseId(browseIdOrPlaylistId);
    final first = await _ytmusic.constructRequest(
      'browse',
      body: {'browseId': browseId},
    );

    final header = _findFirstMapWithKeys(first, const {
      'musicResponsiveHeaderRenderer',
      'musicDetailHeaderRenderer',
      'musicEditablePlaylistDetailHeaderRenderer',
    });

    final title =
        _runsText(header?['title']) ??
        _runsText(
          _dig(first, ['microformat', 'microformatDataRenderer', 'title']),
        ) ??
        fallbackTitle ??
        'Playlist';
    final subtitle =
        _runsText(header?['subtitle']) ??
        _runsText(header?['straplineTextOne']) ??
        fallbackSubtitle ??
        '';
    final thumbnail =
        _bestThumbUrl(header?['thumbnail']) ??
        _bestThumbUrl(header) ??
        fallbackThumbnail;

    final songs = <Song>[];
    final seen = <String>{};
    void addSongs(List<Song> pageSongs) {
      for (final song in pageSongs) {
        if (seen.add(song.id)) songs.add(song);
      }
    }

    addSongs(_extractSongsFromCollectionResponse(first));
    String? token = _collectionNextToken(first);
    int page = 0;
    while (token != null && page < 20) {
      page++;
      final data = await _ytmusic.constructRequest(
        'browse',
        query: {'continuation': token},
      );
      addSongs(_extractSongsFromCollectionResponse(data));
      token = _collectionNextToken(data);
    }

    return MusicCollection(
      id: browseId,
      title: title,
      subtitle: subtitle,
      thumbnailUrl: thumbnail,
      songs: songs,
    );
  }

  String _normalizeBrowseId(String id) {
    if (id.startsWith('VL') ||
        id.startsWith('MPRE') ||
        id.startsWith('UC') ||
        id.startsWith('MPSP')) {
      return id;
    }
    return 'VL$id';
  }

  List<Song> _extractSongsFromCollectionResponse(dynamic response) {
    final songs = <Song>[];
    void visit(dynamic node) {
      if (node is Map) {
        final item = _map(node['musicResponsiveListItemRenderer']);
        if (item != null) {
          final song = _parseResponsiveSong(item);
          if (song != null) {
            songs.add(song);
            return;
          }
        }
        for (final value in node.values) {
          visit(value);
        }
      } else if (node is List) {
        for (final value in node) {
          visit(value);
        }
      }
    }

    visit(response);
    return songs;
  }

  String? _collectionNextToken(dynamic response) {
    final continuationContents = _map(_map(response)?['continuationContents']);
    if (continuationContents != null) {
      for (final value in continuationContents.values) {
        final inner = _map(value);
        if (inner != null) {
          final token = _tokenFromShelf(inner);
          if (token != null) return token;
        }
      }
    }

    String? found;
    void visit(dynamic node) {
      if (found != null) return;
      if (node is Map) {
        for (final key in const [
          'musicPlaylistShelfRenderer',
          'musicShelfRenderer',
        ]) {
          final shelf = _map(node[key]);
          if (shelf != null) {
            final token = _tokenFromShelf(shelf);
            if (token != null) {
              found = token;
              return;
            }
          }
        }
        for (final value in node.values) {
          visit(value);
        }
      } else if (node is List) {
        for (final value in node) {
          visit(value);
        }
      }
    }

    visit(response);
    return found;
  }

  String? _tokenFromShelf(Map<String, dynamic> shelf) {
    for (final cont in _list(shelf['continuations'])) {
      final token = _dig(cont, ['nextContinuationData', 'continuation']);
      if (token is String && token.isNotEmpty) return token;
    }
    for (final item in _list(shelf['contents'])) {
      final token = _dig(item, [
        'continuationItemRenderer',
        'continuationEndpoint',
        'continuationCommand',
        'token',
      ]);
      if (token is String && token.isNotEmpty) return token;
    }
    return null;
  }

  Future<List<Song>> getRelatedSongs(String videoId) async {
    if (videoId.isEmpty) return [];
    try {
      await _ensureInit();
      final results = await _ytmusic.getUpNexts(videoId);
      final seen = <String>{videoId};
      final songs = <Song>[];
      for (final item in results) {
        final id = item.videoId;
        if (id.isEmpty || !seen.add(id)) continue;
        final title = item.title.trim();
        if (title.isEmpty) continue;
        songs.add(
          Song(
            id: id,
            title: title,
            artist: item.artists.name,
            thumbnailUrl:
                _bestThumbFromObjects(item.thumbnails) ?? _fallbackThumb(id),
            duration: item.duration > 0
                ? Duration(seconds: item.duration)
                : null,
          ),
        );
        if (songs.length >= 40) break;
      }
      return songs;
    } catch (e) {
      debugPrint('RELATED ERROR: $e');
      return [];
    }
  }

  Map<String, dynamic>? _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }

  List<dynamic> _list(dynamic value) => value is List ? value : const [];

  dynamic _dig(dynamic node, List<dynamic> path) {
    dynamic current = node;
    for (final key in path) {
      if (current is Map) {
        current = current[key];
      } else if (current is List &&
          key is int &&
          key >= 0 &&
          key < current.length) {
        current = current[key];
      } else {
        return null;
      }
    }
    return current;
  }

  String? _runsText(dynamic node) {
    if (node == null) return null;
    if (node is String) {
      final t = node.trim();
      return t.isEmpty ? null : t;
    }
    final map = _map(node);
    if (map == null) return null;
    final runs = _list(map['runs']);
    if (runs.isNotEmpty) {
      final text = runs
          .map((r) => _map(r)?['text']?.toString() ?? '')
          .join()
          .trim();
      if (text.isNotEmpty) return text;
    }
    final text = map['text'];
    if (text is String && text.trim().isNotEmpty) return text.trim();
    final simple = map['simpleText'];
    if (simple is String && simple.trim().isNotEmpty) return simple.trim();
    if (text is Map) return _runsText(text);
    return null;
  }

  String? _columnText(dynamic column) {
    final map = _map(column);
    if (map == null) return null;
    for (final value in map.values) {
      final renderer = _map(value);
      if (renderer != null && renderer.containsKey('text')) {
        final text = _runsText(renderer['text']);
        if (text != null) return text;
      }
    }
    return null;
  }

  String? _bestThumbUrl(dynamic node) {
    String? bestUrl;
    int bestScore = -1;
    void visit(dynamic n) {
      if (n is Map) {
        if (n.containsKey('thumbnails')) {
          for (final t in _list(n['thumbnails'])) {
            final m = _map(t);
            if (m == null) continue;
            final url = m['url'];
            if (url is! String || url.isEmpty) continue;
            final w = m['width'] is num ? (m['width'] as num).toInt() : 0;
            final h = m['height'] is num ? (m['height'] as num).toInt() : 0;
            final score = (w > 0 && h > 0) ? w * h : 1;
            if (score > bestScore) {
              bestScore = score;
              bestUrl = url;
            }
          }
        }
        for (final value in n.values) {
          visit(value);
        }
      } else if (n is List) {
        for (final value in n) {
          visit(value);
        }
      }
    }

    visit(node);
    return bestUrl;
  }

  String? _bestThumbFromObjects(List<ThumbnailFull> thumbs) {
    if (thumbs.isEmpty) return null;
    String? url;
    int best = -1;
    for (final t in thumbs) {
      final score = (t.width > 0 && t.height > 0) ? t.width * t.height : 1;
      if (score > best && t.url.isNotEmpty) {
        best = score;
        url = t.url;
      }
    }
    return url;
  }

  String _fallbackThumb(String videoId) =>
      'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';

  Duration? _parseDurationText(String? text) {
    if (text == null) return null;
    final match = RegExp(r'(\d{1,2}:\d{2}(?::\d{2})?)').firstMatch(text);
    if (match == null) return null;
    final parts = match.group(1)!.split(':').map(int.tryParse).toList();
    if (parts.any((p) => p == null)) return null;
    if (parts.length == 2) {
      return Duration(minutes: parts[0]!, seconds: parts[1]!);
    }
    if (parts.length == 3) {
      return Duration(hours: parts[0]!, minutes: parts[1]!, seconds: parts[2]!);
    }
    return null;
  }

  Map<String, dynamic>? _findFirstMapWithKeys(dynamic node, Set<String> keys) {
    if (node is Map) {
      for (final key in keys) {
        final inner = _map(node[key]);
        if (inner != null) return inner;
      }
      for (final value in node.values) {
        final found = _findFirstMapWithKeys(value, keys);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final value in node) {
        final found = _findFirstMapWithKeys(value, keys);
        if (found != null) return found;
      }
    }
    return null;
  }
}
