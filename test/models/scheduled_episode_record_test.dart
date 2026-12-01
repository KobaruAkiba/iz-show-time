import 'package:flutter_test/flutter_test.dart';
import 'package:iz_show_time_tracker/core/notifications/scheduled/scheduled_episode_policy.dart';
import 'package:iz_show_time_tracker/core/notifications/scheduled/scheduled_episode_record.dart';

void main() {
  group('ScheduledEpisodeRecord', () {
    test('round-trips through JSON', () {
      final record = ScheduledEpisodeRecord(
        episodeId: 42,
        showId: 7,
        fireAt: DateTime(2026, 12, 3, 18),
      );

      final restored = ScheduledEpisodeRecord.fromJson(record.toJson());

      expect(restored.episodeId, 42);
      expect(restored.showId, 7);
      expect(restored.fireAt, DateTime(2026, 12, 3, 18));
    });

    test('exposes the notification id of its episode', () {
      final record = ScheduledEpisodeRecord(
        episodeId: 42,
        showId: 7,
        fireAt: DateTime(2026, 12, 3, 18),
      );

      expect(record.notificationId, scheduledEpisodeNotificationId(42));
    });
  });
}
