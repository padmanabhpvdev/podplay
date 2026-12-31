import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/music_models.dart';
import '../services/audio_handler.dart';
import '../widgets/artwork.dart';
import '../widgets/vu_icon.dart';

Future<void> showQueueSheet(
  BuildContext context,
  MusicAudioHandler handler, {
  int initialTab = 0,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => QueueSheet(handler: handler, initialTab: initialTab),
  );
}

class QueueSheet extends StatelessWidget {
  final MusicAudioHandler handler;
  final int initialTab;

  const QueueSheet({super.key, required this.handler, this.initialTab = 0});

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height * 0.82;
    return DefaultTabController(
      length: 2,
      initialIndex: initialTab,
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            const SizedBox(height: 8),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.24),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const TabBar(
              tabs: [
                Tab(text: 'Queue'),
                Tab(text: 'Related'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _QueueTab(handler: handler),
                  _RelatedTab(handler: handler),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QueueTab extends StatelessWidget {
  final MusicAudioHandler handler;

  const _QueueTab({required this.handler});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MediaItem?>(
      stream: handler.mediaItem,
      initialData: handler.mediaItem.value,
      builder: (context, itemSnapshot) {
        final currentItem = itemSnapshot.data;
        return StreamBuilder<List<MediaItem>>(
          stream: handler.queue,
          initialData: handler.queue.value,
          builder: (context, queueSnapshot) {
            final items = queueSnapshot.data ?? const <MediaItem>[];
            if (items.isEmpty) {
              return const Center(
                child: Text(
                  'Queue is empty',
                  style: TextStyle(color: Colors.grey),
                ),
              );
            }

            int currentIndex = currentItem == null
                ? 0
                : items.indexWhere((item) => item.id == currentItem.id);
            if (currentIndex < 0) currentIndex = 0;

            return ReorderableListView.builder(
              padding: const EdgeInsets.only(top: 8, bottom: 24),
              buildDefaultDragHandles: false,
              itemCount: items.length,
              onReorderItem: handler.reorderQueue,
              itemBuilder: (context, index) {
                final item = items[index];
                final isCurrent = index == currentIndex;
                final isUpcoming = index > currentIndex;
                return _QueueTile(
                  key: ObjectKey(item),
                  item: item,
                  isCurrent: isCurrent,
                  dragIndex: isUpcoming ? index : null,
                  onTap: isCurrent
                      ? null
                      : () => handler.skipToQueueItem(index),
                  onRemove: isCurrent
                      ? null
                      : () => handler.removeQueueItemAt(index),
                );
              },
            );
          },
        );
      },
    );
  }
}

class _QueueTile extends StatelessWidget {
  final MediaItem item;
  final bool isCurrent;
  final int? dragIndex;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  const _QueueTile({
    super.key,
    required this.item,
    this.isCurrent = false,
    this.dragIndex,
    this.onTap,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final artUrl = item.artUri?.toString();

    return ListTile(
      dense: true,
      onTap: onTap,
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      leading: Stack(
        alignment: Alignment.center,
        children: [
          Artwork(url: artUrl, size: 44, radius: 4, iconSize: 20),
          if (isCurrent)
            Container(
              width: 44,
              height: 44,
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
        item.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 14,
          fontWeight: isCurrent ? FontWeight.w600 : FontWeight.normal,
          color: isCurrent ? theme.colorScheme.primary : null,
        ),
      ),
      subtitle: Text(
        item.artist ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (item.duration != null)
            Text(
              formatDuration(item.duration),
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
          if (onRemove != null)
            IconButton(
              iconSize: 18,
              visualDensity: VisualDensity.compact,
              icon: const Icon(LucideIcons.x),
              tooltip: 'Remove',
              onPressed: onRemove,
            ),
          if (dragIndex != null)
            ReorderableDragStartListener(
              index: dragIndex!,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                child: Icon(
                  LucideIcons.gripHorizontal,
                  size: 20,
                  color: Colors.grey,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RelatedTab extends StatelessWidget {
  final MusicAudioHandler handler;

  const _RelatedTab({required this.handler});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: handler.relatedLoadingNotifier,
      builder: (context, loading, _) {
        return ValueListenableBuilder<List<Song>>(
          valueListenable: handler.relatedNotifier,
          builder: (context, songs, _) {
            if (loading && songs.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (songs.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No related songs found',
                    style: TextStyle(color: Colors.grey),
                  ),
                ),
              );
            }

            return StreamBuilder<MediaItem?>(
              stream: handler.mediaItem,
              initialData: handler.mediaItem.value,
              builder: (context, itemSnapshot) {
                final currentId = itemSnapshot.data?.id;
                return ListView.builder(
                  padding: const EdgeInsets.only(top: 8, bottom: 24),
                  itemCount: songs.length,
                  itemBuilder: (context, index) {
                    final song = songs[index];
                    final isCurrent = currentId == song.id;
                    final theme = Theme.of(context);
                    return ListTile(
                      contentPadding: const EdgeInsets.only(left: 16, right: 4),
                      leading: Stack(
                        alignment: Alignment.center,
                        children: [
                          Artwork(
                            url: song.artUri?.toString(),
                            size: 44,
                            radius: 4,
                            iconSize: 20,
                          ),
                          if (isCurrent)
                            Container(
                              width: 44,
                              height: 44,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: Colors.black45,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const AnimatedVuIcon(
                                size: 22,
                                color: Colors.white,
                              ),
                            ),
                        ],
                      ),
                      title: Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: isCurrent
                              ? FontWeight.w600
                              : FontWeight.normal,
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
                          if (song.duration != null)
                            Text(
                              formatDuration(song.duration),
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.grey,
                              ),
                            ),
                          PopupMenuButton<String>(
                            icon: const Icon(
                              LucideIcons.ellipsisVertical,
                              size: 20,
                            ),
                            tooltip: 'More',
                            onSelected: (value) {
                              if (value == 'next') {
                                handler.playNext(song);
                                _showMessage(
                                  context,
                                  'Playing next: ${song.title}',
                                );
                              } else {
                                handler.addToQueue(song);
                                _showMessage(
                                  context,
                                  'Added to queue: ${song.title}',
                                );
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'next',
                                child: Text('Play next'),
                              ),
                              PopupMenuItem(
                                value: 'queue',
                                child: Text('Add to queue'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      onTap: () {
                        final wasCurrent =
                            handler.mediaItem.value?.id == song.id;
                        Navigator.of(context).pop();
                        if (!wasCurrent) handler.playSong(song);
                      },
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  void _showMessage(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }
}
