import '../../constants/app_constants.dart';
import 'upcoming_episode.dart';

/// Notification id for the scheduled notification of [episodeId].
int scheduledEpisodeNotificationId(int episodeId) =>
    AppConstants.scheduledNotificationIdBase + episodeId;

/// Whether [id] belongs to the scheduled-episode range.
bool isScheduledEpisodeNotificationId(int id) =>
    id >= AppConstants.scheduledNotificationIdBase;

/// Local instant at which the notification of an episode aired on [airDate]
/// is delivered.
DateTime scheduledFireAt(DateTime airDate) => DateTime(
      airDate.year,
      airDate.month,
      airDate.day,
      AppConstants.scheduledNotificationHour,
    );

/// Episodes worth scheduling: still to fire after [now], airing within the
/// horizon and not watched yet. Sorted by fire time then show id, and capped
/// at [AppConstants.maxScheduledEpisodeNotifications].
List<UpcomingEpisode> episodesToSchedule({
  required Iterable<UpcomingEpisode> upcoming,
  required Set<int> watchedEpisodeIds,
  required DateTime now,
}) {
  // Calendar days, like the aired-recently check: air dates have no time.
  final today = DateTime(now.year, now.month, now.day);
  bool inHorizon(DateTime airDate) {
    final aired = DateTime(airDate.year, airDate.month, airDate.day);
    return aired.difference(today).inDays <=
        AppConstants.scheduledNotificationHorizonDays;
  }

  final eligible = [
    for (final episode in upcoming)
      if (scheduledFireAt(episode.airDate).isAfter(now) &&
          inHorizon(episode.airDate) &&
          !watchedEpisodeIds.contains(episode.episodeId))
        episode,
  ]..sort((a, b) {
      final byFireTime =
          scheduledFireAt(a.airDate).compareTo(scheduledFireAt(b.airDate));
      return byFireTime != 0 ? byFireTime : a.showId.compareTo(b.showId);
    });

  return eligible.take(AppConstants.maxScheduledEpisodeNotifications).toList();
}
