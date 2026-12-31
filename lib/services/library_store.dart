import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/music_models.dart';

class LibraryStore {
  LibraryStore._();

  static final LibraryStore instance = LibraryStore._();

  static const _dbName = 'podplay_library.db';
  static const _defaultPlaylistName = 'Favorites';
  static const _historyRetentionDays = 14;

  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  Future<Database>? _dbFuture;

  Future<Database> _database() {
    _dbFuture ??= _open();
    return _dbFuture!;
  }

  Future<Database> _open() async {
    try {
      final dbPath = p.join(await getDatabasesPath(), _dbName);
      final db = await openDatabase(
        dbPath,
        version: 4,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 3) {
            await db.execute('''
              CREATE INDEX IF NOT EXISTS idx_history_played_at
              ON history (played_at DESC)
            ''');
          }
          if (oldVersion < 4) {
            await db.delete(
              'history',
              where: 'song_id IN (?, ?, ?, ?, ?, ?, ?)',
              whereArgs: const [
                'JGwWNGJdvx8',
                '4NRXx6U8ABQ',
                '2Vv-BfVoq4g',
                '7wtfhZwyrcc',
                '60ItHLz5WEA',
                'kJQP7kiw5Fk',
                'RgKAFK5djSk',
              ],
            );
            await db.execute('DROP TABLE IF EXISTS app_meta');
          }
        },
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE playlists (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              is_default INTEGER NOT NULL DEFAULT 0,
              created_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE playlist_songs (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              playlist_id INTEGER NOT NULL,
              song_id TEXT NOT NULL,
              title TEXT NOT NULL,
              artist TEXT NOT NULL DEFAULT '',
              thumbnail_url TEXT,
              duration_ms INTEGER,
              position INTEGER NOT NULL DEFAULT 0,
              added_at INTEGER NOT NULL,
              UNIQUE (playlist_id, song_id),
              FOREIGN KEY (playlist_id) REFERENCES playlists (id)
                ON DELETE CASCADE
            )
          ''');
          await db.execute('''
            CREATE TABLE history (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              song_id TEXT NOT NULL UNIQUE,
              title TEXT NOT NULL,
              artist TEXT NOT NULL DEFAULT '',
              thumbnail_url TEXT,
              duration_ms INTEGER,
              played_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE INDEX IF NOT EXISTS idx_history_played_at
            ON history (played_at DESC)
          ''');
        },
      );
      await _ensureDefaultPlaylist(db);
      return db;
    } catch (_) {
      _dbFuture = null;
      rethrow;
    }
  }

  Future<void> _ensureDefaultPlaylist(Database db) async {
    final rows = await db.query(
      'playlists',
      columns: ['id'],
      where: 'is_default = 1',
      limit: 1,
    );
    if (rows.isNotEmpty) return;
    await db.insert('playlists', {
      'name': _defaultPlaylistName,
      'is_default': 1,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  void _bumpRevision() {
    revision.value = revision.value + 1;
  }

  Future<List<LibraryPlaylist>> getPlaylists() async {
    final db = await _database();
    final rows = await db.rawQuery('''
      SELECT
        p.id,
        p.name,
        p.is_default,
        (SELECT COUNT(*) FROM playlist_songs ps WHERE ps.playlist_id = p.id)
          AS song_count,
        (SELECT COALESCE(
            NULLIF(ps.thumbnail_url, ''),
            'https://i.ytimg.com/vi/' || ps.song_id || '/hqdefault.jpg'
          )
          FROM playlist_songs ps
          WHERE ps.playlist_id = p.id
          ORDER BY ps.position ASC
          LIMIT 1) AS cover_url
      FROM playlists p
      ORDER BY p.is_default DESC, p.name COLLATE NOCASE ASC
    ''');
    return rows.map(_playlistFromRow).toList();
  }

  LibraryPlaylist _playlistFromRow(Map<String, Object?> row) {
    return LibraryPlaylist(
      id: row['id'] as int,
      name: row['name'] as String,
      isDefault: (row['is_default'] as int? ?? 0) == 1,
      songCount: row['song_count'] as int? ?? 0,
      coverUrl: row['cover_url'] as String?,
    );
  }

  Future<LibraryPlaylistDetail?> getPlaylist(int id) async {
    final db = await _database();
    final rows = await db.query(
      'playlists',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    final songRows = await db.query(
      'playlist_songs',
      where: 'playlist_id = ?',
      whereArgs: [id],
      orderBy: 'position ASC, added_at ASC',
    );
    final songs = songRows.map(_songFromRow).toList();
    return LibraryPlaylistDetail(
      playlist: LibraryPlaylist(
        id: row['id'] as int,
        name: row['name'] as String,
        isDefault: (row['is_default'] as int? ?? 0) == 1,
        songCount: songs.length,
        coverUrl: songs.isEmpty ? null : songs.first.artUri?.toString(),
      ),
      songs: songs,
    );
  }

  Song _songFromRow(Map<String, Object?> row) {
    final durationMs = row['duration_ms'] as int?;
    return Song(
      id: row['song_id'] as String,
      title: row['title'] as String,
      artist: row['artist'] as String? ?? '',
      thumbnailUrl: row['thumbnail_url'] as String?,
      duration: durationMs == null ? null : Duration(milliseconds: durationMs),
    );
  }

  Future<int> createPlaylist(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Playlist name cannot be empty');
    }
    final db = await _database();
    final id = await db.insert('playlists', {
      'name': trimmed,
      'is_default': 0,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
    _bumpRevision();
    return id;
  }

  Future<void> renamePlaylist(int id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Playlist name cannot be empty');
    }
    final db = await _database();
    await db.update(
      'playlists',
      {'name': trimmed},
      where: 'id = ?',
      whereArgs: [id],
    );
    _bumpRevision();
  }

  Future<bool> deletePlaylist(int id) async {
    final db = await _database();
    final rows = await db.query(
      'playlists',
      columns: ['is_default'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return false;
    if ((rows.first['is_default'] as int? ?? 0) == 1) return false;
    await db.delete('playlists', where: 'id = ?', whereArgs: [id]);
    _bumpRevision();
    return true;
  }

  Future<bool> addSongToPlaylist(int playlistId, Song song) async {
    if (song.id.isEmpty) return false;
    final db = await _database();
    final added = await db.transaction((txn) async {
      final existing = await txn.query(
        'playlist_songs',
        columns: ['id'],
        where: 'playlist_id = ? AND song_id = ?',
        whereArgs: [playlistId, song.id],
        limit: 1,
      );
      if (existing.isNotEmpty) return false;

      final nextPosRows = await txn.rawQuery(
        'SELECT COALESCE(MAX(position), -1) + 1 AS next_pos '
        'FROM playlist_songs WHERE playlist_id = ?',
        [playlistId],
      );
      final nextPos = nextPosRows.first['next_pos'] as int? ?? 0;
      await txn.insert('playlist_songs', {
        'playlist_id': playlistId,
        'song_id': song.id,
        'title': song.title,
        'artist': song.artist,
        'thumbnail_url': song.artUri?.toString(),
        'duration_ms': song.duration?.inMilliseconds,
        'position': nextPos,
        'added_at': DateTime.now().millisecondsSinceEpoch,
      });
      return true;
    });
    if (added) _bumpRevision();
    return added;
  }

  Future<List<Song>> getPlaylistSongs() async {
    final db = await _database();
    final rows = await db.rawQuery('''
      SELECT
        ps.song_id,
        ps.title,
        ps.artist,
        ps.thumbnail_url,
        ps.duration_ms
      FROM playlist_songs ps
      INNER JOIN playlists p ON p.id = ps.playlist_id
      ORDER BY
        p.is_default DESC,
        p.name COLLATE NOCASE ASC,
        ps.position ASC,
        ps.added_at ASC
    ''');
    return rows.map(_songFromRow).toList();
  }

  Future<void> removeSongFromPlaylist(int playlistId, String songId) async {
    final db = await _database();
    await db.delete(
      'playlist_songs',
      where: 'playlist_id = ? AND song_id = ?',
      whereArgs: [playlistId, songId],
    );
    _bumpRevision();
  }

  Future<Set<int>> playlistIdsContainingSong(String songId) async {
    final db = await _database();
    final rows = await db.query(
      'playlist_songs',
      columns: ['playlist_id'],
      where: 'song_id = ?',
      whereArgs: [songId],
    );
    return rows.map((row) => row['playlist_id'] as int).toSet();
  }

  int _historyCutoffMs() {
    final now = DateTime.now();
    return DateTime(
      now.year,
      now.month,
      now.day - _historyRetentionDays,
    ).millisecondsSinceEpoch;
  }

  Future<void> _pruneHistory(DatabaseExecutor db) async {
    await db.delete(
      'history',
      where: 'played_at < ?',
      whereArgs: [_historyCutoffMs()],
    );
  }

  Future<void> recordPlayed(Song song) async {
    if (song.id.isEmpty) return;
    final db = await _database();
    await db.transaction((txn) async {
      await txn.insert(
        'history',
        {
          'song_id': song.id,
          'title': song.title,
          'artist': song.artist,
          'thumbnail_url': song.artUri?.toString(),
          'duration_ms': song.duration?.inMilliseconds,
          'played_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _pruneHistory(txn);
    });
    _bumpRevision();
  }

  Future<List<HistoryEntry>> getHistory() async {
    final db = await _database();
    await _pruneHistory(db);
    final rows = await db.query('history', orderBy: 'played_at DESC');
    return rows.map((row) {
      return HistoryEntry(
        song: _songFromRow(row),
        playedAt: DateTime.fromMillisecondsSinceEpoch(
          row['played_at'] as int,
        ),
      );
    }).toList();
  }

  Future<void> removeHistoryEntry(String songId) async {
    final db = await _database();
    await db.delete('history', where: 'song_id = ?', whereArgs: [songId]);
    _bumpRevision();
  }

  Future<void> clearHistory() async {
    final db = await _database();
    await db.delete('history');
    _bumpRevision();
  }
}
