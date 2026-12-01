import 'package:flutter_test/flutter_test.dart';
import 'package:iz_show_time_tracker/core/notifications/scheduled/scheduled_episode_policy.dart';
import 'package:iz_show_time_tracker/core/notifications/scheduled/upcoming_episode.dart';

UpcomingEpisode _episode({
  int showId = 1,
  int episodeId = 100,
  required DateTime airDate,
}) => UpcomingEpisode(
  showId: showId,
  showTitle: 'Show $showId',
  episodeId: episodeId,
  seasonNumber: 1,
  episodeNumber: 1,
  episodeName: 'Pilot',
  airDate: airDate,
);

void main() {
  final now = DateTime(2026, 12, 1, 12);

  List<UpcomingEpisode> run(
    List<UpcomingEpisode> upcoming, {
    Set<int> watched = const {},
    DateTime? at,
  }) => episodesToSchedule(
    upcoming: upcoming,
    watchedEpisodeIds: watched,
    now: at ?? now,
  );

  group('scheduledFireAt', () {
    test('fires at 18:00 local on the air date', () {
      expect(scheduledFireAt(DateTime(2026, 12, 3)), DateTime(2026, 12, 3, 18));
    });
  });

  group('episodesToSchedule', () {
    test('keeps an episode airing today before 18:00', () {
      final result = run([_episode(airDate: DateTime(2026, 12, 1))]);
      expect(result, hasLength(1));
    });

    test('drops an episode airing today after 18:00', () {
      final result = run(
        [_episode(airDate: DateTime(2026, 12, 1))],
        at: DateTime(2026, 12, 1, 18, 30),
      );
      expect(result, isEmpty);
    });

    test('drops episodes beyond the 30-day horizon', () {
      final result = run([
        _episode(episodeId: 1, airDate: DateTime(2026, 12, 31)),
        _episode(episodeId: 2, airDate: DateTime(2027, 1, 1)),
      ]);
      expect(result.map((e) => e.episodeId), [1]);
    });

    test('drops episodes already watched', () {
      final result = run([
        _episode(episodeId: 1, airDate: DateTime(2026, 12, 5)),
        _episode(episodeId: 2, airDate: DateTime(2026, 12, 5)),
      ], watched: {1});
      expect(result.map((e) => e.episodeId), [2]);
    });

    test('orders by fire time, then by show id', () {
      final result = run([
        _episode(showId: 3, episodeId: 1, airDate: DateTime(2026, 12, 4)),
        _episode(showId: 2, episodeId: 2, airDate: DateTime(2026, 12, 3)),
        _episode(showId: 1, episodeId: 3, airDate: DateTime(2026, 12, 4)),
      ]);
      expect(result.map((e) => e.episodeId), [2, 3, 1]);
    });

    test('keeps the 50 nearest, ordered by fire time', () {
      final upcoming = [
        for (var i = 0; i < 60; i++)
          _episode(
            showId: i,
            episodeId: i,
            // Reverse order, spread over the horizon, to exercise sorting.
            airDate: DateTime(2026, 12, 1).add(Duration(days: 29 - i % 30)),
          ),
      ];
      final result = run(upcoming);
      expect(result, hasLength(50));
      final fireTimes = result.map((e) => scheduledFireAt(e.airDate)).toList();
      expect(fireTimes, [...fireTimes]..sort());
      expect(result.first.airDate, DateTime(2026, 12, 1));
    });
  });

  group('notification ids', () {
    test('never collide with the summary id', () {
      expect(scheduledEpisodeNotificationId(1), isNot(1));
      expect(isScheduledEpisodeNotificationId(1), isFalse);
      expect(
        isScheduledEpisodeNotificationId(scheduledEpisodeNotificationId(42)),
        isTrue,
      );
    });

    test('add the episode id to the base', () {
      expect(scheduledEpisodeNotificationId(42), 1000000042);
    });
  });
}
