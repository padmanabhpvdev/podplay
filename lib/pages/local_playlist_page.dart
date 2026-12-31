import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../main.dart' show audioHandlerNotifier;
import '../models/music_models.dart';
import '../services/library_store.dart';
import '../widgets/artwork.dart';
import '../widgets/playlist_name_dialog.dart';
import '../widgets/vu_icon.dart';

class LocalPlaylistPage extends StatefulWidget {
  final int playlistId;

  const LocalPlaylistPage({super.key, required this.playlistId});

  @override
  State<LocalPlaylistPage> createState() => _LocalPlaylistPageState();
}

class _LocalPlaylistPageState extends State<LocalPlaylistPage> {
  final _store = LibraryStore.instance;
  LibraryPlaylistDetail? _detail;
  bool _loading = true;
  bool _missing = false;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    _store.revision.addListener(_onLibraryChanged);
    _load();
  }

  @override
  void dispose() {
    _store.revision.removeListener(_onLibraryChanged);
    super.dispose();
  }

  void _onLibraryChanged() {
    if (_deleting) return;
    _load(silent: true);
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _missing = false;
      });
    }
    try {
      final detail = await _store.getPlaylist(widget.playlistId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _missing = detail == null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _missing = true;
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

  Future<void> _rename() async {
    final detail = _detail;
    if (detail == null) return;
    final name = await showPlaylistNameDialog(
      context,
      title: 'Rename playlist',
      confirmLabel: 'Save',
      initialName: detail.playlist.name,
    );
    if (name == null || !mounted) return;
    try {
      await _store.renamePlaylist(detail.playlist.id, name);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not rename playlist')));
    }
  }

  Future<void> _delete() async {
    final detail = _detail;
    if (detail == null) return;
    if (detail.playlist.isDefault) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The default playlist cannot be deleted')),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete playlist?'),
        content: Text(
          '"${detail.playlist.name}" and its saved songs will be removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deleting = true);
    _store.revision.removeListener(_onLibraryChanged);
    try {
      final deleted = await _store.deletePlaylist(detail.playlist.id);
      if (!mounted) return;
      if (!deleted) {
        setState(() => _deleting = false);
        _store.revision.addListener(_onLibraryChanged);
        return;
      }
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(
        SnackBar(content: Text('Deleted "${detail.playlist.name}"')),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _deleting = false);
      _store.revision.addListener(_onLibraryChanged);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not delete playlist')));
    }
  }

  Future<void> _removeSong(Song song) async {
    final detail = _detail;
    if (detail == null) return;
    try {
      await _store.removeSongFromPlaylist(detail.playlist.id, song.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Removed "${song.title}" from playlist'),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not remove song')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final title = detail?.playlist.name ?? 'Playlist';

    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (detail != null)
            PopupMenuButton<String>(
              tooltip: 'Playlist options',
              icon: const Icon(LucideIcons.ellipsisVertical),
              onSelected: (value) {
                if (value == 'rename') _rename();
                if (value == 'delete') _delete();
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'rename',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(LucideIcons.pencil, size: 20),
                    title: Text('Rename'),
                  ),
                ),
                if (!detail.playlist.isDefault)
                  const PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(LucideIcons.trash2, size: 20),
                      title: Text('Delete'),
                    ),
                  ),
              ],
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _missing || detail == null
          ? const Center(
              child: Text(
                'Playlist not found',
                style: TextStyle(color: Colors.grey),
              ),
            )
          : _buildContent(detail),
    );
  }

  Widget _buildContent(LibraryPlaylistDetail detail) {
    final songs = detail.songs;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Artwork(
                url: detail.playlist.coverUrl,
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
                      detail.playlist.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      detail.playlist.isDefault
                          ? 'Default playlist'
                          : 'Your playlist',
                      style: TextStyle(fontSize: 13, color: Colors.grey[400]),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${songs.length} ${songs.length == 1 ? 'song' : 'songs'}',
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
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.listMusic,
                          size: 40,
                          color: Colors.grey,
                        ),
                        SizedBox(height: 12),
                        Text(
                          'No songs yet',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: 6),
                        Text(
                          'Use the add-to-playlist button on the top right of the player to add songs here.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                )
              : ValueListenableBuilder(
                  valueListenable: audioHandlerNotifier,
                  builder: (context, handler, _) {
                    if (handler == null) {
                      return _buildSongList(songs, null);
                    }
                    return StreamBuilder<MediaItem?>(
                      stream: handler.mediaItem,
                      initialData: handler.mediaItem.value,
                      builder: (context, snapshot) {
                        return _buildSongList(songs, snapshot.data);
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSongList(List<Song> songs, MediaItem? currentItem) {
    final theme = Theme.of(context);
    return ListView.builder(
      primary: false,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: songs.length,
      itemBuilder: (context, index) {
        final song = songs[index];
        final isCurrent = currentItem?.id == song.id;
        return ListTile(
          contentPadding: const EdgeInsets.only(left: 12, right: 4),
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
              color: isCurrent ? theme.colorScheme.primary : null,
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
              Text(
                formatDuration(song.duration),
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              IconButton(
                iconSize: 18,
                visualDensity: VisualDensity.compact,
                tooltip: 'Remove from playlist',
                icon: const Icon(LucideIcons.x),
                onPressed: () => _removeSong(song),
              ),
            ],
          ),
          onTap: () => _playAt(songs, index),
        );
      },
    );
  }
}
