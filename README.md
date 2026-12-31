<div align="center">
  <img src="assets/icon.jpg" alt="Icon" width="100" style="border-radius: 50%;">
  <h1>PodPlay</h1>
</div>



PodPlay is an online music player for Android built with Flutter. Stream music, create local playlists, revisit your listening history, and tune the sound with a 5-band equalizer.

**Version:** 1.0.0+1

> [!NOTE]
> The PlayPod App (APK) is available on Release page

## Features

- **Home**
  - Your Picks 3×3 grid built from your History and playlists.
  - Taste-based related songs load in the background without blocking the grid.
  - Curated music sections from the music catalog.

- **Search**
  - Search songs and albums with suggestions.
  - Play songs directly from search results.

- **Player**
  - Persistent mini player across all tabs.
  - Full-screen Now Playing screen with animated artwork and swipe gestures.
  - Queue management, shuffle, repeat modes, and 10-second double-tap seeking.
  - Add the currently playing song to any playlist from the top-right action.

- **Library**
  - Local playlists backed by SQLite.
  - Create, rename, and delete playlists.
  - Default **Favorites** playlist that cannot be deleted.
  - History tab grouped into **Today**, **Yesterday**, **1 Week Ago**, and **2 Weeks Ago**.
  - History automatically keeps only the last 2 weeks of songs.
  - Clear history option.

- **Audio & Settings**
  - 5-band equalizer with presets, manual gain sliders, and reset.
  - Player artwork modes: Single, Stacked, and Vinyl.
  - Background playback with media notification controls.
  - Saved audio and player preferences.


## Tech Stack

| Area | Package |
| --- | --- |
| Framework | Flutter, Dart SDK `^3.12.2` |
| Music catalog | `dart_ytmusic_api` |
| Audio streaming | `darttubefix` |
| Playback | `just_audio`, `audio_service` |
| Local storage | `sqflite`, `path`, `path_provider` |
| Icons | `lucide_icons_flutter` |
| External links | `url_launcher` |
| Launcher icons | `flutter_launcher_icons` |

## Getting Started

### Prerequisites

- Flutter SDK compatible with Dart `^3.12.2`
- Android Studio or Xcode for the target platform
- Internet connection for music search, home sections, and streaming
### Downloading the code

```bash
git clone https://github.com/padmanabhpvdev/podplay.git
```

### Open the downloaded location and Run Locally

```bash
flutter pub get
flutter run
```

### Regenerate Launcher Icons

```bash
dart run flutter_launcher_icons
```

## Project Structure

```text
lib/
  main.dart
  models/
    music_models.dart
  pages/
    homepage.dart
    searchpage.dart
    librarypage.dart
    local_playlist_page.dart
    playlistpage.dart
    playerpage.dart
    queue_sheet.dart
    settingspage.dart
    aboutpage.dart
  services/
    audio_handler.dart
    library_store.dart
    music_repository.dart
    settings_store.dart
  widgets/
    add_to_playlist_sheet.dart
    artwork.dart
    marquee_text.dart
    mini_player.dart
    playlist_name_dialog.dart
    vu_icon.dart
assets/
  icon.jpg
test/
  widget_test.dart
```

## Local Data

- Library data is stored locally in SQLite (`podplay_library.db`).
- Tables include `playlists`, `playlist_songs`, and `history`.
- The default playlist **Favorites** is created automatically.
- History is pruned to 14 calendar days.
- No example or seeded SQLite data is included; fresh installs start clean.
- Playback preferences are stored locally on the device.

## Developer

**Padmanabh P V** — Developer & Maintainer

- Website: <https://padmanabhpv.vercel.app>
- GitHub: <https://github.com/padmanabhpvdev>
- Email: <padmanabhpv2k04@gmail.com>
- Telegram: <https://t.me/PadmanabhPV_DEVeloper>
- Instagram: <https://www.instagram.com/padmanabh.in>

## Tests

```bash
flutter analyze
flutter test
```
