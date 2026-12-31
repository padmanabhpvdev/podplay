import 'dart:ui' show PointerDeviceKind;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'pages/homepage.dart';
import 'pages/librarypage.dart';
import 'pages/searchpage.dart';
import 'pages/settingspage.dart';
import 'services/audio_handler.dart';
import 'widgets/mini_player.dart';

final ValueNotifier<MusicAudioHandler?> audioHandlerNotifier =
    ValueNotifier<MusicAudioHandler?>(null);

MusicAudioHandler? get audioHandler => audioHandlerNotifier.value;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  PaintingBinding.instance.imageCache.maximumSize = 150;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 50 * 1024 * 1024;
  await _initAudioService();
  runApp(const PodPlayApp());
}

Future<void> _initAudioService() async {
  try {
    final handler = await AudioService.init(
      builder: () => MusicAudioHandler(),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.podplay.audio',
        androidNotificationChannelName: 'PodPlay Playback',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
      ),
    ).timeout(const Duration(seconds: 10));
    audioHandlerNotifier.value = handler;
    await handler.loadSavedSettings();
    await handler.applySavedAudioEffects();
  } catch (e, st) {
    debugPrint('AudioService init failed: $e\n$st');
  }
}

class PodPlayApp extends StatelessWidget {
  const PodPlayApp({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF6A0DAD),
      brightness: Brightness.dark,
      surface: const Color(0xFF0F0F0F),
    );

    return MaterialApp(
      title: 'PodPlay',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const _AppScrollBehavior(),
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme,
        actionIconTheme: ActionIconThemeData(
          backButtonIconBuilder: (_) => const Icon(LucideIcons.chevronLeft),
          closeButtonIconBuilder: (_) => const Icon(LucideIcons.x),
        ),
        scaffoldBackgroundColor: const Color(0xFF0F0F0F),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0F0F0F),
          surfaceTintColor: Colors.transparent,
        ),
      ),
      home: const MainShell(),
    );
  }
}

class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.unknown,
  };
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  bool _nestedCanPop = false;
  final ValueNotifier<int> _tabIndex = ValueNotifier<int>(0);
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  static const _pages = [
    HomeScreen(),
    SearchScreen(),
    LibraryScreen(),
    SettingsScreen(),
  ];

  @override
  void dispose() {
    _tabIndex.dispose();
    super.dispose();
  }

  void _onDestinationSelected(int i) {
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    _tabIndex.value = i;
    setState(() => _index = i);
  }

  bool get _canExitApp => !_nestedCanPop && _index == 0;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _canExitApp,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        final navigator = _navigatorKey.currentState;
        if (_nestedCanPop && navigator != null) {
          navigator.pop();
          return;
        }
        if (_index != 0) {
          _onDestinationSelected(0);
        }
      },
      child: Scaffold(
        body: Column(
          children: [
            Expanded(
              child: NotificationListener<NavigationNotification>(
                onNotification: (notification) {
                  final canPop = notification.canHandlePop;
                  if (canPop != _nestedCanPop) {
                    setState(() => _nestedCanPop = canPop);
                  }
                  return false;
                },
                child: HeroControllerScope.none(
                  child: Navigator(
                    key: _navigatorKey,
                    onGenerateRoute: (settings) => MaterialPageRoute<void>(
                      settings: settings,
                      builder: (_) => ValueListenableBuilder<int>(
                        valueListenable: _tabIndex,
                        builder: (_, index, _) =>
                            IndexedStack(index: index, children: _pages),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const MiniPlayer(),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _onDestinationSelected,
          destinations: const [
            NavigationDestination(icon: Icon(LucideIcons.house), label: 'Home'),
            NavigationDestination(
              icon: Icon(LucideIcons.search),
              label: 'Search',
            ),
            NavigationDestination(
              icon: Icon(LucideIcons.library),
              label: 'Library',
            ),
            NavigationDestination(
              icon: Icon(LucideIcons.settings),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}
