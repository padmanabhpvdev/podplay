import 'package:flutter_test/flutter_test.dart';

import 'package:podplay/models/music_models.dart';
import 'package:podplay/widgets/artwork.dart';

void main() {
  test('formatDuration formats minutes and hours', () {
    expect(formatDuration(Duration.zero), '');
    expect(formatDuration(const Duration(seconds: 5)), '0:05');
    expect(formatDuration(const Duration(minutes: 3, seconds: 7)), '3:07');
    expect(
      formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '1:02:03',
    );
  });

  test('HistoryPeriod groups days into the four history buckets', () {
    final now = DateTime(2026, 12, 31, 15, 30);
    HistoryPeriod period(int daysAgo) {
      final played = DateTime(
        now.year,
        now.month,
        now.day - daysAgo,
        10,
      );
      return HistoryPeriod.fromPlayedAt(played, now: now);
    }

    expect(period(0), HistoryPeriod.today);
    expect(period(1), HistoryPeriod.yesterday);
    expect(period(2), HistoryPeriod.weekAgo);
    expect(period(7), HistoryPeriod.weekAgo);
    expect(period(8), HistoryPeriod.twoWeeksAgo);
    expect(period(14), HistoryPeriod.twoWeeksAgo);
  });
}
