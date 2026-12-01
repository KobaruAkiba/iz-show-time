import 'upcoming_episode.dart';

/// OS-level scheduling of episode notifications. Abstracts the platform
/// plugin so the reconcile logic can be tested without it.
abstract interface class ScheduledNotificationGateway {
  /// Ids of pending OS notifications in the scheduled-episode range.
  Future<Set<int>> pendingScheduledIds();

  /// Returns false when not initialized or on plugin error.
  Future<bool> scheduleEpisode(UpcomingEpisode episode, DateTime fireAt);

  Future<void> cancelScheduled(int notificationId);
}
