import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../main.dart' show audioHandlerNotifier;
import '../models/music_models.dart';
import '../services/music_repository.dart';
import '../widgets/artwork.dart';
import '../widgets/vu_icon.dart';

class PlaylistPage extends StatefulWidget {
  final String id;
  final String? initialTitle;
  final String? initialSubtitle;
  final String? initialThumbnail;

  const PlaylistPage({
    super.key,
    required this.id,
    this.initialTitle,
    this.initialSubtitle,
    this.initialThumbnail,
  });

  @override
  State<PlaylistPage> createState() => _PlaylistPageState();
}

class _PlaylistPageState extends State<PlaylistPage> {
  final _repo = MusicRepository();
  MusicCollection? _collection;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final collection = await _repo.getCollection(
        widget.id,
        fallbackTitle: widget.initialTitle,
        fallbackSubtitle: widget.initialSubtitle,
        fallbackThumbnail: widget.initialThumbnail,
      );
      if (!mounted) return;
      setState(() {
        _collection = collection;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load playlist';
        _loading = false;
      });
    }
  }

  Future<void> _playAt(List<Song> songs, int index) async {
    final handler = audioHandlerNotifier.value;
    if (handler == null || songs.isEmpty) return;
    final ok = await handler.playSong(
      songs[index],
      queue: songs,
      startIndex: index,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not play this song')));
    }
  }

  Future<void> _shuffle(List<Song> songs) async {
    if (songs.isEmpty) return;
    final shuffled = List<Song>.from(songs)..shuffle();
    await _playAt(shuffled, 0);
  }

  @override
  Widget build(BuildContext context) {
    final collection = _collection;
    final title = collection?.title ?? widget.initialTitle ?? 'Playlist';

    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _load,
                    icon: const Icon(LucideIcons.refreshCw),
                    label: const Text('Retry'),
                  ),
                ],
              ),
            )
          : _buildContent(context, collection!),
    );
  }

  Widget _buildContent(BuildContext context, MusicCollection collection) {
    final songs = collection.songs;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Artwork(
                url: collection.thumbnailUrl,
                size: 132,
                radius: 12,
                iconSize: 48,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      collection.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (collection.subtitle.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        collection.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: Colors.grey[400]),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      '${songs.length} songs',
                      style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: songs.isEmpty ? null : () => _playAt(songs, 0),
                  icon: const Icon(LucideIcons.play),
                  label: const Text('Play'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: songs.isEmpty ? null : () => _shuffle(songs),
                  icon: const Icon(LucideIcons.shuffle),
                  label: const Text('Shuffle'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: songs.isEmpty
              ? const Center(
                  child: Text(
                    'No playable songs found',
                    style: TextStyle(color: Colors.grey),
                  ),
                )
              : ValueListenableBuilder(
                  valueListenable: audioHandlerNotifier,
                  builder: (context, handler, _) {
                    if (handler == null) {
                      return _buildSongList(songs, null, null);
                    }
                    return StreamBuilder<MediaItem?>(
                      stream: handler.mediaItem,
                      initialData: handler.mediaItem.value,
                      builder: (context, snapshot) {
                        return _buildSongList(songs, snapshot.data, handler);
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSongList(
    List<Song> songs,
    MediaItem? currentItem,
    dynamic handler,
  ) {
    return ListView.builder(
      primary: false,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: songs.length,
      itemBuilder: (context, index) {
        final song = songs[index];
        final isCurrent = currentItem?.id == song.id;
        return ListTile(
          contentPadding: const EdgeInsets.only(left: 12, right: 16),
          leading: Stack(
            alignment: Alignment.center,
            children: [
              Artwork(
                url: song.artUri?.toString(),
                size: 46,
                radius: 4,
                iconSize: 20,
              ),
              if (isCurrent)
                Container(
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.black45,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const AnimatedVuIcon(size: 22, color: Colors.white),
                ),
            ],
          ),
          title: Text(
            song.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: isCurrent ? FontWeight.w600 : FontWeight.normal,
              color: isCurrent ? Theme.of(context).colorScheme.primary : null,
            ),
          ),
          subtitle: Text(
            song.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
          trailing: Text(
            formatDuration(song.duration),
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          onTap: () => _playAt(songs, index),
        );
      },
    );
  }
}

class AllPlaylistsPage extends StatelessWidget {
  final List<HomeSection> sections;

  const AllPlaylistsPage({super.key, required this.sections});

  @override
  Widget build(BuildContext context) {
    final seen = <String>{};
    final cards = <HomeCard>[];
    for (final section in sections) {
      for (final card in section.items) {
        if (card.type == HomeCardType.song || card.browseId == null) continue;
        if (seen.add(card.browseId!)) cards.add(card);
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('All Playlists')),
      body: cards.isEmpty
          ? const Center(
              child: Text(
                'No playlists found',
                style: TextStyle(color: Colors.grey),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: cards.length,
              itemBuilder: (context, index) {
                final card = cards[index];
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 2,
                  ),
                  leading: Artwork(
                    url: card.artworkUrl,
                    size: 54,
                    radius: 8,
                    iconSize: 24,
                  ),
                  title: Text(
                    card.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    card.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () {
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
                  },
                );
              },
            ),
    );
  }
}

class SongListPage extends StatefulWidget {
  final String title;
  final List<Song>? initialSongs;
  final Future<List<Song>> Function()? loader;

  const SongListPage({
    super.key,
    required this.title,
    this.initialSongs,
    this.loader,
  }) : assert(initialSongs != null || loader != null);

  @override
  State<SongListPage> createState() => _SongListPageState();
}

class _SongListPageState extends State<SongListPage> {
  List<Song>? _songs;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialSongs != null) {
      _songs = widget.initialSongs;
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final loaded = await widget.loader!();
      if (!mounted) return;
      setState(() {
        _songs = loaded;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load songs';
        _loading = false;
      });
    }
  }

  Future<void> _playAt(int index) async {
    final handler = audioHandlerNotifier.value;
    final songs = _songs;
    if (handler == null || songs == null || songs.isEmpty) return;
    final ok = await handler.playSong(
      songs[index],
      queue: songs,
      startIndex: index,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not play this song')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _load,
                    icon: const Icon(LucideIcons.refreshCw),
                    label: const Text('Retry'),
                  ),
                ],
              ),
            )
          : (_songs == null || _songs!.isEmpty)
          ? const Center(
              child: Text(
                'No songs found',
                style: TextStyle(color: Colors.grey),
              ),
            )
          : ValueListenableBuilder(
              valueListenable: audioHandlerNotifier,
              builder: (context, handler, _) {
                if (handler == null) {
                  return _buildList(null, null);
                }
                return StreamBuilder<MediaItem?>(
                  stream: handler.mediaItem,
                  initialData: handler.mediaItem.value,
                  builder: (context, snapshot) {
                    return _buildList(snapshot.data, handler);
                  },
                );
              },
            ),
    );
  }

  Widget _buildList(MediaItem? currentItem, dynamic handler) {
    final songs = _songs!;
    return ListView.builder(
      primary: false,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: songs.length,
      itemBuilder: (context, index) {
        final song = songs[index];
        final isCurrent = currentItem?.id == song.id;
        return ListTile(
          contentPadding: const EdgeInsets.only(left: 12, right: 16),
          leading: Artwork(
            url: song.artUri?.toString(),
            size: 46,
            radius: 4,
            iconSize: 20,
          ),
          title: Text(
            song.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: isCurrent ? FontWeight.w600 : FontWeight.normal,
              color: isCurrent ? Theme.of(context).colorScheme.primary : null,
            ),
          ),
          subtitle: Text(
            song.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isCurrent) ...[
                const AnimatedVuIcon(size: 20, color: Colors.white),
                const SizedBox(width: 8),
              ],
              Text(
                formatDuration(song.duration),
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
          onTap: () => _playAt(index),
        );
      },
    );
  }
}
