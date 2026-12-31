import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/music_models.dart';
import '../services/library_store.dart';
import 'artwork.dart';
import 'playlist_name_dialog.dart';

Future<String?> showAddToPlaylistSheet(BuildContext context, Song song) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _AddToPlaylistSheet(song: song),
  );
}

class _AddToPlaylistSheet extends StatefulWidget {
  final Song song;

  const _AddToPlaylistSheet({required this.song});

  @override
  State<_AddToPlaylistSheet> createState() => _AddToPlaylistSheetState();
}

class _AddToPlaylistSheetState extends State<_AddToPlaylistSheet> {
  final _store = LibraryStore.instance;
  List<LibraryPlaylist> _playlists = const [];
  Set<int> _containing = const {};
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait<Object>([
        _store.getPlaylists(),
        _store.playlistIdsContainingSong(widget.song.id),
      ]);
      if (!mounted) return;
      setState(() {
        _playlists = results[0] as List<LibraryPlaylist>;
        _containing = results[1] as Set<int>;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _addToPlaylist(LibraryPlaylist playlist) async {
    if (_busy) return;
    if (_containing.contains(playlist.id)) {
      Navigator.of(context).pop('Already in ${playlist.name}');
      return;
    }
    setState(() => _busy = true);
    try {
      await _store.addSongToPlaylist(playlist.id, widget.song);
      if (!mounted) return;
      Navigator.of(context).pop('Added to ${playlist.name}');
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not add to playlist')),
      );
    }
  }

  Future<void> _createAndAdd() async {
    if (_busy) return;
    final name = await showPlaylistNameDialog(context);
    if (name == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final id = await _store.createPlaylist(name);
      await _store.addSongToPlaylist(id, widget.song);
      if (!mounted) return;
      Navigator.of(context).pop('Added to $name');
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not create playlist')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxHeight = MediaQuery.of(context).size.height * 0.7;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.24),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  Artwork(
                    url: widget.song.artUri?.toString(),
                    size: 44,
                    radius: 6,
                    iconSize: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Add to playlist',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: CircularProgressIndicator(),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 12),
                  children: [
                    ListTile(
                      leading: const Icon(LucideIcons.circlePlus),
                      title: const Text('New playlist'),
                      onTap: _busy ? null : _createAndAdd,
                    ),
                    for (final playlist in _playlists)
                      ListTile(
                        leading: playlist.coverUrl != null
                            ? Artwork(
                                url: playlist.coverUrl,
                                size: 44,
                                radius: 6,
                                iconSize: 20,
                              )
                            : CircleAvatar(
                                backgroundColor: theme
                                    .colorScheme
                                    .surfaceContainerHighest,
                                child: Icon(
                                  playlist.isDefault
                                      ? LucideIcons.heart
                                      : LucideIcons.listMusic,
                                  size: 20,
                                ),
                              ),
                        title: Text(
                          playlist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${playlist.songCount} ${playlist.songCount == 1 ? 'song' : 'songs'}'
                          '${playlist.isDefault ? ' • Default' : ''}',
                        ),
                        trailing: _containing.contains(playlist.id)
                            ? Icon(
                                LucideIcons.check,
                                color: theme.colorScheme.primary,
                              )
                            : const Icon(LucideIcons.plus, size: 20),
                        onTap: _busy ? null : () => _addToPlaylist(playlist),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
