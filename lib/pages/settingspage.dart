import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../main.dart' show audioHandler, audioHandlerNotifier;
import '../services/audio_handler.dart';
import 'aboutpage.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AndroidEqualizerParameters? _eqParams;
  bool _eqLoading = false;
  String? _eqError;

  @override
  void initState() {
    super.initState();
    _loadEqualizer();
  }

  Future<void> _loadEqualizer() async {
    final handler = audioHandler;
    if (handler == null) return;
    setState(() {
      _eqLoading = true;
      _eqError = null;
    });
    try {
      final params = await handler.getEqParams();
      if (!mounted) return;
      setState(() {
        _eqParams = params;
        if (params == null) {
          _eqError = 'Equalizer parameters unavailable on this device/platform.';
        }
      });

      if (params != null) {
        if (handler.eqEnabled.value) {
          await handler.equalizer.setEnabled(true);
          await handler.applyAllEqGains();
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _eqError = '$e');
    } finally {
      if (mounted) setState(() => _eqLoading = false);
    }
  }

  String _formatFreq(int hz) {
    if (hz >= 1000) {
      final k = hz / 1000;
      return k == k.roundToDouble() ? '${k.toInt()}k' : '${k}k';
    }
    return '$hz';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final minDb = _eqParams?.minDecibels ?? -10.0;
    final maxDb = _eqParams?.maxDecibels ?? 10.0;

    return ValueListenableBuilder<MusicAudioHandler?>(
      valueListenable: audioHandlerNotifier,
      builder: (context, handler, _) {
        if (handler == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Settings')),
            body: const Center(child: Text('Player is not ready yet.')),
          );
        }

        return Scaffold(
          appBar: AppBar(title: const Text('Settings')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              _SectionCard(
                title: 'Equalizer',
                subtitle: '5-band equalizer',
                trailing: ValueListenableBuilder<bool>(
                  valueListenable: handler.eqEnabled,
                  builder: (context, enabled, _) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        enabled ? 'On' : 'Off',
                        style: TextStyle(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Switch(
                        value: enabled,
                        onChanged: (v) => handler.setEqEnabled(v),
                      ),
                    ],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_eqLoading)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: LinearProgressIndicator(),
                      ),
                    if (_eqError != null)
                      _InfoBanner(
                        icon: LucideIcons.triangleAlert,
                        text:
                            'Device equalizer unavailable on this platform/device. Controls may not affect audio here. ($_eqError)',
                      ),
                    if (_eqParams != null)
                      _InfoBanner(
                        icon: LucideIcons.info,
                        text:
                            'Device has ${_eqParams!.bands.length} EQ band(s) (${minDb.toStringAsFixed(0)} dB to ${maxDb.toStringAsFixed(0)} dB). The 5 sliders map to the nearest device bands.',
                      ),
                    const SizedBox(height: 10),
                    ValueListenableBuilder<String>(
                      valueListenable: handler.eqPresetName,
                      builder: (context, selected, _) => Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final name in MusicAudioHandler.eqPresets.keys)
                            ChoiceChip(
                              label: Text(name),
                              selected: selected == name,
                              onSelected: (_) => handler.applyEqPreset(name),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 280,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '+${maxDb.toStringAsFixed(0)}',
                                style: const TextStyle(fontSize: 11),
                              ),
                              const Text('0', style: TextStyle(fontSize: 11)),
                              Text(
                                minDb.toStringAsFixed(0),
                                style: const TextStyle(fontSize: 11),
                              ),
                            ],
                          ),
                          const SizedBox(width: 8),
                          for (var i = 0;
                              i < MusicAudioHandler.eqBandFreqs.length;
                              i++)
                            Expanded(
                              child: ValueListenableBuilder<List<double>>(
                                valueListenable: handler.eqGains,
                                builder: (context, gains, _) => _EqBandSlider(
                                  label: _formatFreq(
                                    MusicAudioHandler.eqBandFreqs[i],
                                  ),
                                  value: gains[i],
                                  min: minDb,
                                  max: maxDb,
                                  onChanged: (v) => handler.setEqBandGain(i, v),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => handler.applyEqPreset('Flat'),
                        icon: const Icon(LucideIcons.rotateCcw, size: 16),
                        label: const Text('Reset EQ'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _SectionCard(
                title: 'Player Thumbnail',
                subtitle: 'Choose how artwork is shown in the player',
                child: ValueListenableBuilder<PlayerThumbnailMode>(
                  valueListenable: handler.thumbnailModeNotifier,
                  builder: (context, mode, _) => Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Single'),
                        selected: mode == PlayerThumbnailMode.single,
                        onSelected: (_) =>
                            handler.setThumbnailMode(PlayerThumbnailMode.single),
                      ),
                      ChoiceChip(
                        label: const Text('Stacked'),
                        selected: mode == PlayerThumbnailMode.stacked,
                        onSelected: (_) =>
                            handler.setThumbnailMode(PlayerThumbnailMode.stacked),
                      ),
                      ChoiceChip(
                        label: const Text('Vinyl'),
                        selected: mode == PlayerThumbnailMode.vinyl,
                        onSelected: (_) =>
                            handler.setThumbnailMode(PlayerThumbnailMode.vinyl),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  leading: const Icon(LucideIcons.info),
                  title: const Text(
                    'About PodPlay',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text('App info and developer credits'),
                  trailing: const Icon(LucideIcons.chevronRight),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const AboutPage(),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget child;
  final Widget? trailing;

  const _SectionCard({
    required this.title,
    required this.subtitle,
    required this.child,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 13,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  final IconData icon;
  final String text;

  const _InfoBanner({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EqBandSlider extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  const _EqBandSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Column(
        children: [
          Expanded(
            child: RotatedBox(
              quarterTurns: -1,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 12,
                  ),
                ),
                child: Slider(
                  value: value.clamp(min, max),
                  min: min,
                  max: max,
                  onChanged: onChanged,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(fontSize: 10),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
