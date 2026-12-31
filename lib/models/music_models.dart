class Song {
  final String id;
  final String title;
  final String artist;
  final String? thumbnailUrl;
  final Duration? duration;

  const Song({
    required this.id,
    required this.title,
    this.artist = '',
    this.thumbnailUrl,
    this.duration,
  });

  Uri? get artUri {
    if (thumbnailUrl != null && thumbnailUrl!.isNotEmpty) {
      return Uri.tryParse(thumbnailUrl!);
    }
    if (id.isNotEmpty) {
      return Uri.tryParse('https://i.ytimg.com/vi/$id/hqdefault.jpg');
    }
    return null;
  }
}

class SearchAlbum {
  final String id;
  final String title;
  final String artist;
  final int? year;
  final String? thumbnailUrl;

  const SearchAlbum({
    required this.id,
    required this.title,
    this.artist = '',
    this.year,
    this.thumbnailUrl,
  });

  String get subtitle {
    final parts = <String>[
      if (artist.isNotEmpty) artist,
      if (year != null) '$year',
    ];
    return parts.join(' • ');
  }
}

class SearchResults {
  final List<Song> songs;
  final List<SearchAlbum> albums;

  const SearchResults({this.songs = const [], this.albums = const []});

  bool get isEmpty => songs.isEmpty && albums.isEmpty;
}

enum HomeCardType { song, playlist, album }

class HomeCard {
  final HomeCardType type;
  final String title;
  final String subtitle;
  final String? thumbnailUrl;

  final Song? song;

  final String? browseId;

  final int? localPlaylistId;

  const HomeCard({
    required this.type,
    required this.title,
    this.subtitle = '',
    this.thumbnailUrl,
    this.song,
    this.browseId,
    this.localPlaylistId,
  });

  String? get artworkUrl {
    if (thumbnailUrl != null && thumbnailUrl!.isNotEmpty) return thumbnailUrl;
    return song?.artUri?.toString();
  }
}

class HomeSection {
  final String title;
  final List<HomeCard> items;

  const HomeSection({required this.title, required this.items});
}

class MusicCollection {
  final String id;
  final String title;
  final String subtitle;
  final String? thumbnailUrl;
  final List<Song> songs;

  const MusicCollection({
    required this.id,
    required this.title,
    required this.subtitle,
    this.thumbnailUrl,
    required this.songs,
  });
}

class LibraryPlaylist {
  final int id;
  final String name;
  final bool isDefault;
  final int songCount;
  final String? coverUrl;

  const LibraryPlaylist({
    required this.id,
    required this.name,
    required this.isDefault,
    this.songCount = 0,
    this.coverUrl,
  });
}

class LibraryPlaylistDetail {
  final LibraryPlaylist playlist;
  final List<Song> songs;

  const LibraryPlaylistDetail({
    required this.playlist,
    required this.songs,
  });
}

class HistoryEntry {
  final Song song;
  final DateTime playedAt;

  const HistoryEntry({required this.song, required this.playedAt});
}

enum HistoryPeriod {
  today('Today'),
  yesterday('Yesterday'),
  weekAgo('1 Week Ago'),
  twoWeeksAgo('2 Weeks Ago');

  final String label;

  const HistoryPeriod(this.label);

  static HistoryPeriod fromPlayedAt(DateTime playedAt, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final today = DateTime(current.year, current.month, current.day);
    final played = DateTime(playedAt.year, playedAt.month, playedAt.day);
    final daysAgo = today.difference(played).inDays;
    if (daysAgo <= 0) return HistoryPeriod.today;
    if (daysAgo == 1) return HistoryPeriod.yesterday;
    if (daysAgo <= 7) return HistoryPeriod.weekAgo;
    return HistoryPeriod.twoWeeksAgo;
  }
}
