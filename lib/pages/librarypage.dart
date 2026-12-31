import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../main.dart' show audioHandlerNotifier;
import '../models/music_models.dart';
import '../services/library_store.dart';
import '../widgets/artwork.dart';
import '../widgets/playlist_name_dialog.dart';
import 'local_playlist_page.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen>
    with SingleTickerProviderStateMixin {
  final _store = LibraryStore.instance;
  late final TabController _tabController;

  List<LibraryPlaylist> _playlists = const [];
  List<HistoryEntry> _history = const [];
  bool _playlistsLoading = true;
  bool _historyLoading = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(_onTabChanged);
    _store.revision.addListener(_onLibraryChanged);
    _loadPlaylists();
    _loadHistory();
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _store.revision.removeListener(_onLibraryChanged);
    _tabController.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (mounted) setState(() {});
  }

  void _onLibraryChanged() {
    _loadPlaylists(silent: true);
    _loadHistory(silent: true);
  }

  Future<void> _loadPlaylists({bool silent = false}) async {
    if (!silent) setState(() => _playlistsLoading = true);
    try {
      final playlists = await _store.getPlaylists();
      if (!mounted) return;
      setState(() {
        _playlists = playlists;
        _playlistsLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _playlistsLoading = false);
    }
  }

  Future<void> _loadHistory({bool silent = false}) async {
    if (!silent) setState(() => _historyLoading = true);
    try {
      final history = await _store.getHistory();
      if (!mounted) return;
      setState(() {
        _history = history;
        _historyLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _historyLoading = false);
    }
  }

  Future<void> _refresh() async {
    await Future.wait([_loadPlaylists(silent: true), _loadHistory(silent: true)]);
  }

  Future<void> _createPlaylist() async {
    final name = await showPlaylistNameDialog(context);
    if (name == null || !mounted) return;
    try {
      await _store.createPlaylist(name);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Created "$name"')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not create playlist')));
    }
  }

  Future<void> _renamePlaylist(LibraryPlaylist playlist) async {
    final name = await showPlaylistNameDialog(
      context,
      title: 'Rename playlist',
      confirmLabel: 'Save',
      initialName: playlist.name,
    );
    if (name == null || !mounted) return;
    try {
      await _store.renamePlaylist(playlist.id, name);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not rename playlist')));
    }
  }

  Future<void> _deletePlaylist(LibraryPlaylist playlist) async {
    if (playlist.isDefault) {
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
          '"${playlist.name}" and its saved songs will be removed.',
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
    try {
      final deleted = await _store.deletePlaylist(playlist.id);
      if (!mounted) return;
      if (deleted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Deleted "${playlist.name}"')),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not delete playlist')));
    }
  }

  Future<void> _clearHistory() async {
    if (_history.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear history?'),
        content: const Text('Your listening history will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _store.clearHistory();
  }

  Future<void> _playHistory(HistoryEntry entry) async {
    final handler = audioHandlerNotifier.value;
    if (handler == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Player is not ready yet')));
      return;
    }
    final songs = _history.map((entry) => entry.song).toList();
    final index = songs.indexWhere((song) => song.id == entry.song.id);
    if (index < 0) return;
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

  void _openPlaylist(LibraryPlaylist playlist) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LocalPlaylistPage(playlistId: playlist.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final onPlaylistsTab = _tabController.index == 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Library'),
        actions: [
          if (onPlaylistsTab)
            IconButton(
              icon: const Icon(LucideIcons.plus),
              tooltip: 'New playlist',
              onPressed: _createPlaylist,
            )
          else if (_history.isNotEmpty)
            IconButton(
              icon: const Icon(LucideIcons.trash2),
              tooltip: 'Clear history',
              onPressed: _clearHistory,
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Playlists'),
            Tab(text: 'History'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildPlaylistsTab(),
          _buildHistoryTab(),
        ],
      ),
    );
  }

  Widget _buildPlaylistsTab() {
    if (_playlistsLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_playlists.isEmpty) {
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 120),
            Center(
              child: Text(
                'No playlists yet. Tap + to create one.',
                style: TextStyle(color: Colors.grey),
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: _playlists.length,
        itemBuilder: (context, index) {
          final playlist = _playlists[index];
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 4,
            ),
            leading: _playlistArtwork(playlist),
            title: Row(
              children: [
                Flexible(
                  child: Text(
                    playlist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (playlist.isDefault) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(
                        context,
                      ).colorScheme.primary.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'Default',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            subtitle: Text(
              '${playlist.songCount} ${playlist.songCount == 1 ? 'song' : 'songs'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: PopupMenuButton<String>(
              icon: const Icon(LucideIcons.ellipsisVertical),
              tooltip: 'Playlist options',
              onSelected: (value) {
                if (value == 'rename') _renamePlaylist(playlist);
                if (value == 'delete') _deletePlaylist(playlist);
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'rename',
                  child: Row(
                    children: [
                      Icon(LucideIcons.pencil, size: 18),
                      SizedBox(width: 12),
                      Text('Edit name'),
                    ],
                  ),
                ),
                if (!playlist.isDefault)
                  const PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(LucideIcons.trash2, size: 18),
                        SizedBox(width: 12),
                        Text('Delete'),
                      ],
                    ),
                  ),
              ],
            ),
            onTap: () => _openPlaylist(playlist),
          );
        },
      ),
    );
  }

  Widget _playlistArtwork(LibraryPlaylist playlist) {
    if (playlist.coverUrl != null && playlist.coverUrl!.isNotEmpty) {
      return Artwork(
        url: playlist.coverUrl,
        size: 56,
        radius: 8,
        iconSize: 24,
      );
    }
    final theme = Theme.of(context);
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            theme.colorScheme.surface,
            theme.colorScheme.surfaceContainerHighest,
          ],
        ),
      ),
      child: Icon(
        playlist.isDefault ? LucideIcons.heart : LucideIcons.listMusic,
        size: 24,
        color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
      ),
    );
  }

  Widget _buildHistoryTab() {
    if (_historyLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_history.isEmpty) {
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 120),
            Icon(LucideIcons.history, size: 44, color: Colors.grey),
            SizedBox(height: 12),
            Center(
              child: Text(
                'No history yet',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            SizedBox(height: 6),
            Center(
              child: Text(
                'Songs you play will show up here.',
                style: TextStyle(color: Colors.grey, fontSize: 13),
              ),
            ),
          ],
        ),
      );
    }
    final grouped = <HistoryPeriod, List<HistoryEntry>>{
      for (final period in HistoryPeriod.values) period: <HistoryEntry>[],
    };
    for (final entry in _history) {
      grouped[HistoryPeriod.fromPlayedAt(entry.playedAt)]!.add(entry);
    }

    final theme = Theme.of(context);
    final children = <Widget>[];
    for (final period in HistoryPeriod.values) {
      final entries = grouped[period]!;
      if (entries.isEmpty) continue;
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            period.label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
              color: theme.colorScheme.primary,
            ),
          ),
        ),
      );
      for (final entry in entries) {
        final song = entry.song;
        children.add(
          ListTile(
            contentPadding: const EdgeInsets.only(left: 12, right: 4),
            leading: Artwork(
              url: song.artUri?.toString(),
              size: 48,
              radius: 6,
              iconSize: 22,
            ),
            title: Text(
              song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              song.artist.isEmpty ? 'Unknown artist' : song.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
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
                  tooltip: 'Remove from history',
                  icon: const Icon(LucideIcons.x),
                  onPressed: () => _store.removeHistoryEntry(song.id),
                ),
              ],
            ),
            onTap: () => _playHistory(entry),
          ),
        );
      }
    }

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        children: children,
      ),
    );
  }
}
