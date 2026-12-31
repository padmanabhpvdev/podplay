import 'dart:async';
import 'dart:math' as math;
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../main.dart' show audioHandlerNotifier;
import '../models/music_models.dart';
import '../services/audio_handler.dart';
import '../services/library_store.dart';
import '../services/music_repository.dart';
import '../widgets/artwork.dart';
import 'local_playlist_page.dart';
import 'playlistpage.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _repo = MusicRepository();
  List<HomeSection> _sections = [];
  List<HomeCard> _picks = [];
  bool _loading = true;
  bool _picksLoading = true;
  int _picksRequest = 0;
  Timer? _picksReloadTimer;
  bool _speedDialOpen = false;

  @override
  void initState() {
    super.initState();
    LibraryStore.instance.revision.addListener(_onLibraryChanged);
    _loadHome();
  }

  @override
  void dispose() {
    LibraryStore.instance.revision.removeListener(_onLibraryChanged);
    _picksReloadTimer?.cancel();
    super.dispose();
  }

  void _onLibraryChanged() {
    _picksReloadTimer?.cancel();
    _picksReloadTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) _loadPicks(silent: true);
    });
  }

  Future<void> _loadHome({bool refresh = false}) async {
    final sections = await _repo.getHomeSections(refresh: refresh);
    if (!mounted) return;
    setState(() {
      _sections = sections;
      _loading = false;
    });
    await _loadPicks();
  }

  Future<void> _loadPicks({bool silent = false}) async {
    final request = ++_picksRequest;
    if (!silent && mounted) {
      setState(() => _picksLoading = true);
    }
    try {
      final local = await _buildLocalPicks();
      if (!mounted || request != _picksRequest) return;
      setState(() {
        _picks = _mergePicks(local.songCards, local.collectionCards);
        _picksLoading = false;
      });

      if (local.seedIds.isNotEmpty) {
        unawaited(_enrichPicksWithTaste(local, request));
      }
    } catch (e) {
      debugPrint('YOUR PICKS LOAD ERROR: $e');
      if (!mounted || request != _picksRequest) return;
      setState(() => _picksLoading = false);
    }
  }

  Future<_LocalPicks> _buildLocalPicks() async {
    final store = LibraryStore.instance;
    final history = await store.getHistory();
    final playlists = await store.getPlaylists();

    final allPlaylistSongs = await store.getPlaylistSongs();
    final playlistSongs = <Song>[];
    final seenPlaylistSongs = <String>{};
    for (final song in allPlaylistSongs) {
      if (seenPlaylistSongs.add(song.id)) playlistSongs.add(song);
    }

    final collectionCards = <HomeCard>[];
    for (final playlist in playlists) {
      if (collectionCards.length >= 2) break;
      collectionCards.add(
        HomeCard(
          type: HomeCardType.playlist,
          title: playlist.name,
          subtitle:
              '${playlist.songCount} ${playlist.songCount == 1 ? 'song' : 'songs'}',
          thumbnailUrl: playlist.coverUrl,
          localPlaylistId: playlist.id,
        ),
      );
    }

    final songLimit = 9 - collectionCards.length;
    final songCards = <HomeCard>[];
    final seenSongIds = <String>{};

    void addSong(Song song) {
      if (songCards.length >= songLimit || song.id.isEmpty) return;
      if (!seenSongIds.add(song.id)) return;
      songCards.add(
        HomeCard(
          type: HomeCardType.song,
          title: song.title,
          subtitle: song.artist,
          thumbnailUrl: song.artUri?.toString(),
          song: song,
        ),
      );
    }

    for (final entry in history) {
      if (songCards.length >= songLimit) break;
      addSong(entry.song);
    }

    for (final song in playlistSongs) {
      if (songCards.length >= songLimit) break;
      addSong(song);
    }

    final seedIds = <String>[];
    final seedSeen = <String>{};
    for (final entry in history) {
      if (seedIds.length >= 2) break;
      if (seedSeen.add(entry.song.id)) seedIds.add(entry.song.id);
    }
    for (final song in playlistSongs) {
      if (seedIds.length >= 3) break;
      if (seedSeen.add(song.id)) seedIds.add(song.id);
    }
    for (final entry in history) {
      if (seedIds.length >= 3) break;
      if (seedSeen.add(entry.song.id)) seedIds.add(entry.song.id);
    }

    return _LocalPicks(
      songCards: songCards,
      collectionCards: collectionCards,
      seedIds: seedIds,
    );
  }

  Future<void> _enrichPicksWithTaste(_LocalPicks local, int request) async {
    final seeds = local.seedIds.take(3).toList();
    if (seeds.isEmpty) return;

    List<List<Song>> relatedLists;
    try {
      final futures = seeds.map(
        (id) => _repo.getRelatedSongs(
          id,
        ).timeout(const Duration(seconds: 8), onTimeout: () => const <Song>[]),
      );
      relatedLists = await Future.wait<List<Song>>(futures).timeout(
        const Duration(seconds: 10),
        onTimeout: () => <List<Song>>[],
      );
    } catch (_) {
      return;
    }
    if (!mounted || request != _picksRequest) return;

    final songLimit = 9 - local.collectionCards.length;

    final baseCount = math.min(
      local.songCards.length,
      math.min(4, songLimit),
    );
    final songCards = local.songCards.take(baseCount).toList();
    final seenSongIds = <String>{
      for (final card in songCards)
        if (card.song != null) card.song!.id,
    };
    var addedAny = false;

    void addSong(Song song) {
      if (songCards.length >= songLimit || song.id.isEmpty) return;
      if (!seenSongIds.add(song.id)) return;
      addedAny = true;
      songCards.add(
        HomeCard(
          type: HomeCardType.song,
          title: song.title,
          subtitle: song.artist,
          thumbnailUrl: song.artUri?.toString(),
          song: song,
        ),
      );
    }

    var relatedIndex = 0;
    var progressed = true;
    while (songCards.length < songLimit && progressed) {
      progressed = false;
      for (final list in relatedLists) {
        if (relatedIndex >= list.length) continue;
        addSong(list[relatedIndex]);
        progressed = true;
        if (songCards.length >= songLimit) break;
      }
      relatedIndex++;
    }

    if (!addedAny) return;
    setState(() {
      _picks = _mergePicks(songCards, local.collectionCards);
    });
  }

  List<HomeCard> _mergePicks(
    List<HomeCard> songCards,
    List<HomeCard> collectionCards,
  ) {
    const maxPicks = 9;
    final result = <HomeCard>[];
    var songIndex = 0;
    var collectionIndex = 0;
    while (result.length < maxPicks &&
        (songIndex < songCards.length ||
            collectionIndex < collectionCards.length)) {
      for (var i = 0;
          i < 3 && songIndex < songCards.length && result.length < maxPicks;
          i++) {
        result.add(songCards[songIndex++]);
      }
      if (collectionIndex < collectionCards.length &&
          result.length < maxPicks) {
        result.add(collectionCards[collectionIndex++]);
      }
    }
    return result;
  }

  Future<void> _playSong(Song song) async {
    final handler = audioHandlerNotifier.value;
    if (handler == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Player is not ready yet')));
      return;
    }
    final ok = await handler.playSong(song);
    if (!ok && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not play this song')));
    }
  }

  void _openCard(HomeCard card) {
    if (card.type == HomeCardType.song && card.song != null) {
      _playSong(card.song!);
      return;
    }
    if (card.localPlaylistId != null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LocalPlaylistPage(
            playlistId: card.localPlaylistId!,
          ),
        ),
      );
      return;
    }
    if (card.browseId != null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlaylistPage(
            id: card.browseId!,
            initialTitle: card.title,
            initialSubtitle: card.subtitle,
            initialThumbnail: card.artworkUrl,
          ),
        ),
      );
    }
  }

  List<Song> _collectSongs() {
    final seen = <String>{};
    final songs = <Song>[];
    for (final section in _sections) {
      for (final card in section.items) {
        final song = card.song;
        if (card.type == HomeCardType.song &&
            song != null &&
            seen.add(song.id)) {
          songs.add(song);
        }
      }
    }
    return songs;
  }

  void _openAllSongs() {
    final songs = _collectSongs();
    if (songs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No songs found on Home yet')),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SongListPage(title: 'All Songs', initialSongs: songs),
      ),
    );
  }

  void _openAllPlaylists() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AllPlaylistsPage(sections: _sections),
      ),
    );
  }

  void _openTrending() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SongListPage(
          title: 'Trending',
          loader: () => _repo.searchSongs('trending songs'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(titleSpacing: 12, title: const _PodPlayHeaderTitle()),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: () => _loadHome(refresh: true),
              child: _sections.isEmpty && _picks.isEmpty && !_picksLoading
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: MediaQuery.of(context).size.height * 0.55,
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.cloudOff,
                                  size: 40,
                                  color: Colors.grey,
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  "Couldn't load Home",
                                  style: TextStyle(color: Colors.grey),
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton.icon(
                                  onPressed: () {
                                    setState(() => _loading = true);
                                    _loadHome(refresh: true);
                                  },
                                  icon: const Icon(LucideIcons.refreshCw),
                                  label: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    )
                  : ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: 1 + _sections.length,
                      itemBuilder: (context, index) => index == 0
                          ? _buildYourPicks()
                          : _buildSection(_sections[index - 1]),
                    ),
            ),
      floatingActionButton: _buildSpeedDial(),
    );
  }

  Widget _buildYourPicks() {
    final picks = _picks;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Text(
            'Your Picks',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
        ),
        if (_picksLoading && picks.isEmpty)
          const SizedBox(
            height: 180,
            child: Center(child: CircularProgressIndicator()),
          )
        else if (picks.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              'Play songs or add songs to your playlists to see picks here.',
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final tileWidth = (constraints.maxWidth - 40) / 3;
              final tileHeight = tileWidth + 40;
              final rows = (picks.length / 3).ceil();
              final gridHeight = rows * tileHeight + (rows - 1) * 10;
              return SizedBox(
                height: gridHeight,
                child: GridView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 10,
                    mainAxisExtent: tileHeight,
                  ),
                  itemCount: picks.length,
                  itemBuilder: (context, index) =>
                      _buildPickTile(picks[index], tileWidth),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildPickTile(HomeCard card, double tileWidth) {
    final theme = Theme.of(context);
    final subtitle = card.subtitle.isNotEmpty
        ? card.subtitle
        : switch (card.type) {
            HomeCardType.playlist => 'Playlist',
            HomeCardType.album => 'Album',
            HomeCardType.song => '',
          };
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _openCard(card),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Artwork(
            url: card.artworkUrl,
            size: tileWidth,
            radius: 8,
            iconSize: tileWidth * 0.3,
          ),
          const SizedBox(height: 6),
          Text(
            card.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              height: 1.15,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.15,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection(HomeSection section) {
    if (section.items.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Text(
            section.title,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
        ),
        SizedBox(
          height: 214,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: section.items.length,
            itemBuilder: (context, i) => _buildCard(section.items[i]),
          ),
        ),
      ],
    );
  }

  Widget _buildCard(HomeCard item) {
    return SizedBox(
      width: 150,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _openCard(item),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Artwork(url: item.artworkUrl, size: 142, radius: 8, iconSize: 40),
              const SizedBox(height: 6),
              Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, height: 1.2),
              ),
              if (item.subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  item.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSpeedDial() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (_speedDialOpen)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _speedDialItem(
                    LucideIcons.listMusic,
                    'All Songs',
                    _openAllSongs,
                  ),
                  const SizedBox(height: 6),
                  _speedDialItem(
                    LucideIcons.listVideo,
                    'All Playlists',
                    _openAllPlaylists,
                  ),
                  const SizedBox(height: 6),
                  _speedDialItem(
                    LucideIcons.trendingUp,
                    'Trending',
                    _openTrending,
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _speedDialItem(IconData icon, String label, VoidCallback onTap) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              setState(() => _speedDialOpen = false);
              onTap();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(label, style: const TextStyle(fontSize: 13)),
            ),
          ),
        ),
        const SizedBox(width: 8),
        FloatingActionButton.small(
          heroTag: 'speed-$label',
          onPressed: () {
            setState(() => _speedDialOpen = false);
            onTap();
          },
          child: Icon(icon),
        ),
      ],
    );
  }
}

class _LocalPicks {
  final List<HomeCard> songCards;
  final List<HomeCard> collectionCards;
  final List<String> seedIds;

  const _LocalPicks({
    required this.songCards,
    required this.collectionCards,
    required this.seedIds,
  });
}

class _PodPlayHeaderTitle extends StatelessWidget {
  const _PodPlayHeaderTitle();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MusicAudioHandler?>(
      valueListenable: audioHandlerNotifier,
      builder: (context, handler, _) {
        if (handler == null) return _buildHeader(false);
        return StreamBuilder<MediaItem?>(
          stream: handler.mediaItem,
          initialData: handler.mediaItem.value,
          builder: (context, itemSnapshot) {
            final hasItem = itemSnapshot.data != null;
            return StreamBuilder<PlaybackState>(
              stream: handler.playbackState,
              initialData: handler.playbackState.value,
              builder: (context, stateSnapshot) {
                final playing =
                    hasItem && (stateSnapshot.data?.playing ?? false);
                return _buildHeader(playing);
              },
            );
          },
        );
      },
    );
  }

  Widget _buildHeader(bool playing) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SpinningDiscIcon(animating: playing),
        const SizedBox(width: 10),
        const Text(
          'PodPlay',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
      ],
    );
  }
}

class _SpinningDiscIcon extends StatefulWidget {
  final bool animating;

  const _SpinningDiscIcon({required this.animating});

  @override
  State<_SpinningDiscIcon> createState() => _SpinningDiscIconState();
}

class _SpinningDiscIconState extends State<_SpinningDiscIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    );
    if (widget.animating) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant _SpinningDiscIcon oldWidget) {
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
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) => Transform.rotate(
        angle: _controller.value * math.pi * 2,
        child: child,
      ),
      child: Icon(
        LucideIcons.disc3,
        size: 22,
        color: Colors.white.withValues(alpha: 0.75),
      ),
    );
  }
}
