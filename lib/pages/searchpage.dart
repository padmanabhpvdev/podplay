import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../main.dart' show audioHandlerNotifier;
import '../models/music_models.dart';
import '../services/music_repository.dart';
import '../widgets/artwork.dart';
import '../widgets/vu_icon.dart';
import 'playlistpage.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _repo = MusicRepository();
  List<Song> _results = [];
  List<SearchAlbum> _albums = [];
  bool _searching = false;
  String _lastQuery = '';
  int _searchId = 0;

  Future<void> _doSearch(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final searchId = ++_searchId;
    setState(() {
      _searching = true;
      _lastQuery = trimmed;
    });
    final results = await _repo.searchAll(trimmed);
    if (!mounted || searchId != _searchId) return;
    setState(() {
      _results = results.songs;
      _albums = results.albums;
      _searching = false;
    });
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Autocomplete<String>(
          optionsBuilder: (TextEditingValue value) async {
            final text = value.text.trim();
            if (text.isEmpty) return const Iterable<String>.empty();
            return _repo.getSuggestions(text);
          },
          onSelected: _doSearch,
          fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
            return TextField(
              controller: controller,
              focusNode: focusNode,
              decoration: const InputDecoration(
                hintText: 'Search songs, albums, artists...',
                border: InputBorder.none,
                prefixIcon: Icon(LucideIcons.search),
              ),
              onSubmitted: _doSearch,
            );
          },
          optionsViewBuilder: (context, onSelected, options) {
            return Align(
              alignment: Alignment.topLeft,
              child: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxHeight: 300,
                    maxWidth: 320,
                  ),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: options.length,
                    itemBuilder: (context, i) {
                      final opt = options.elementAt(i);
                      return ListTile(
                        dense: true,
                        leading: const Icon(LucideIcons.search, size: 18),
                        title: Text(opt, style: const TextStyle(fontSize: 14)),
                        onTap: () => onSelected(opt),
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
      ),
      body: _searching
          ? const Center(child: CircularProgressIndicator())
          : _results.isEmpty && _albums.isEmpty
          ? Center(
              child: Text(
                _lastQuery.isEmpty
                    ? 'Type to search'
                    : 'No results for "$_lastQuery"',
                style: TextStyle(color: Colors.grey[500]),
              ),
            )
          : ValueListenableBuilder(
              valueListenable: audioHandlerNotifier,
              builder: (context, handler, _) {
                if (handler == null) return _buildResults(null);
                return StreamBuilder<MediaItem?>(
                  stream: handler.mediaItem,
                  initialData: handler.mediaItem.value,
                  builder: (context, snapshot) {
                    return _buildResults(snapshot.data);
                  },
                );
              },
            ),
    );
  }

  void _openAlbum(SearchAlbum album) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistPage(
          id: album.id,
          initialTitle: album.title,
          initialSubtitle: album.subtitle,
          initialThumbnail: album.thumbnailUrl,
        ),
      ),
    );
  }

  Widget _buildResults(MediaItem? currentItem) {
    final children = <Widget>[];

    if (_albums.isNotEmpty) {
      children.add(_buildCategoryHeader('Albums'));
      children.add(
        SizedBox(
          height: 204,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: _albums.length,
            itemBuilder: (context, i) => _buildAlbumCard(_albums[i]),
          ),
        ),
      );
    }

    if (_results.isNotEmpty) {
      children.add(_buildCategoryHeader('Songs'));
      for (final song in _results) {
        children.add(_buildSongTile(song, currentItem));
      }
    }

    return ListView(
      primary: false,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      children: children,
    );
  }

  Widget _buildCategoryHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
      ),
    );
  }

  Widget _buildAlbumCard(SearchAlbum album) {
    return SizedBox(
      width: 144,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _openAlbum(album),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Artwork(
                url: album.thumbnailUrl,
                size: 136,
                radius: 8,
                iconSize: 38,
              ),
              const SizedBox(height: 6),
              Text(
                album.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, height: 1.2),
              ),
              if (album.subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  album.subtitle,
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

  Widget _buildSongTile(Song song, MediaItem? currentItem) {
    final isCurrent = currentItem?.id == song.id;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      leading: Artwork(
        url: song.artUri?.toString(),
        size: 48,
        radius: 4,
        iconSize: 22,
      ),
      title: Text(
        song.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: isCurrent ? FontWeight.w600 : FontWeight.normal,
          color: isCurrent ? Theme.of(context).colorScheme.primary : null,
        ),
      ),
      subtitle: Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (song.duration != null)
            Text(
              formatDuration(song.duration),
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          const SizedBox(width: 6),
          if (isCurrent)
            const AnimatedVuIcon(size: 20, color: Colors.white)
          else
            const Icon(LucideIcons.play),
        ],
      ),
      onTap: () => _playSong(song),
    );
  }
}
