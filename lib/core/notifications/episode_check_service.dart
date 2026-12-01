import 'package:flutter/foundation.dart';

import '../../data/models/catalogue_item.dart';
import '../../data/models/new_episode_alert.dart';
import '../../data/repositories/background_check_outbox.dart';
import '../../data/repositories/hive_user_data_store.dart';
import '../../data/services/tmdb_service.dart';
import '../background/background_task_kind.dart';
import '../constants/app_constants.dart';
import '../network/network_feedback.dart';
import 'episode_notification_policy.dart';
import 'new_episode_checker.dart';
import 'new_episodes_summary.dart';
import 'notification_service.dart';

/// Raises the new episodes notification for [summary]; when [silent] it
/// updates the notification without sound or vibration. Completes with
/// `true` only if the notification was shown.
typedef NewEpisodesNotifier = Future<bool> Function(
  NewEpisodesSummary summary, {
  required bool silent,
});

/// [shows] ordered by id, starting after [resumeAfterShowId] and wrapping.
@visibleForTesting
List<TvShow> rotateShowsAfter(List<TvShow> shows, int? resumeAfterShowId) {
  final sorted = [...shows]..sort((a, b) => a.id.compareTo(b.id));
  if (resumeAfterShowId == null) return sorted;
  final start = sorted.indexWhere((show) => show.id > resumeAfterShowId);
  if (start <= 0) return sorted;
  return [...sorted.sublist(start), ...sorted.sublist(0, start)];
}

/// Runs the periodic episode check from the background isolate.
class EpisodeCheckService {
  EpisodeCheckService._();

  /// Native periodic task: refreshes alerts and raises a system notification
  /// when the app is not in foreground. Eligible episodes aired recently,
  /// were not notified yet, and are not already in the catalogue; the
  /// notification shows how many were notified since the app was last open.
  ///
  /// The UI isolate owns the user-data boxes: this only reads a snapshot of
  /// them and writes its result to [BackgroundCheckOutbox].
  static Future<void> runNativeBackgroundCheck({
    required TmdbService tmdbService,
    required BackgroundTaskKind taskKind,
  }) async {
    final snapshot = await HiveUserDataStore.readSnapshot();
    if (snapshot == null) return;

    final outbox = await BackgroundCheckOutbox.openForWriting();
    try {
      await checkAndStore(
        snapshot: snapshot,
        tmdbService: tmdbService,
        outbox: outbox,
        notify: (summary, {required silent}) =>
            NotificationService().showNewEpisodesNotification(
          summary: summary,
          silent: silent,
        ),
        taskKind: taskKind,
        deadline: taskKind == BackgroundTaskKind.periodic
            ? DateTime.now().add(AppConstants.periodicBackgroundCheckBudget)
            : null,
      );
    } finally {
      await outbox.close();
    }
  }

  /// Checks the followed shows of [snapshot] block by block, saving to
  /// [outbox] after each block.
  ///
  /// The OS may end a background run at any time (about 30 s on iOS): what
  /// the completed blocks found is kept, shows not reached keep their previous
  /// alert, and the next run resumes after the last show checked.
  ///
  /// No new block starts once [clock] reaches [deadline] (when given): the run
  /// ends cleanly and the rotation by `resumeAfterShowId` picks up the
  /// remaining shows at the next run.
  ///
  /// [taskKind] is stored with each save for the diagnostics in Settings.
  @visibleForTesting
  static Future<void> checkAndStore({
    required UserDataSnapshot snapshot,
    required TmdbService tmdbService,
    required BackgroundCheckOutbox outbox,
    required NewEpisodesNotifier notify,
    int blockSize = AppConstants.episodeCheckBlockSize,
    BackgroundTaskKind? taskKind,
    DateTime? deadline,
    DateTime Function() clock = DateTime.now,
  }) async {
    final shows = rotateShowsAfter(
      [
        for (final item in snapshot.catalogue)
          if (item is TvShow && item.isFollowed) item,
      ],
      outbox.resumeAfterShowId,
    );
    final followedIds = {for (final show in shows) show.id};
    final catalogueEpisodeIds = {
      for (final record in snapshot.watchHistory)
        if (!record.isFilm && record.episodeId != null) record.episodeId!,
    };

    // Start from the newest alerts known: a previous run the app has not
    // imported yet, or the ones saved by the app.
    final previous = outbox.result;
    final lastLocalCheck = snapshot.lastEpisodeCheckAt;
    final baseAlerts = previous != null &&
            (lastLocalCheck == null ||
                previous.checkedAt.isAfter(lastLocalCheck))
        ? previous.alerts
        : snapshot.newEpisodeAlerts;
    var alerts = <NewEpisodeAlert>[
      for (final alert in baseAlerts)
        if (followedIds.contains(alert.showId) &&
            !catalogueEpisodeIds.contains(alert.episodeId))
          alert,
    ];
    // Fallback: versions without the outbox kept these ids in the UI-owned
    // meta box.
    var notified = outbox.notifiedEpisodeIds ?? snapshot.notifiedEpisodeIds;
    // Keep only episodes notified after the app last left the foreground:
    // older ones were already seen.
    final seenUntil = snapshot.appLeftForegroundAt;
    var notifiedAt = {
      for (final entry in outbox.notifiedAt.entries)
        if (seenUntil == null || entry.value.isAfter(seenUntil))
          entry.key: entry.value,
    };

    if (shows.isEmpty) {
      await outbox.save(
        alerts: alerts,
        checkedAt: DateTime.now(),
        notifiedEpisodeIds: notified,
        notifiedAt: notifiedAt,
        taskKind: taskKind,
      );
      return;
    }

    final checker = NewEpisodeChecker(tmdbService: tmdbService);
    // Only the run's first notification sounds; later blocks of the same run
    // replace its text silently.
    var alertedThisRun = false;
    for (var start = 0; start < shows.length; start += blockSize) {
      if (deadline != null && !clock().isBefore(deadline)) break;
      final block = shows.sublist(
        start,
        (start + blockSize).clamp(0, shows.length),
      );
      final existing = alerts;
      // All followed shows: Continue Watching includes catch-up on Ended
      // series when a later season's episodes have already aired.
      final result = await NetworkFeedback.runSilent(
        () => checker.checkShows(
          shows: block,
          watchHistory: snapshot.watchHistory,
          forceRefresh: true,
          mergeWithExisting: true,
          existingAlerts: existing,
          persistAlerts: false,
        ),
      );
      alerts = result.allAlerts;

      if (!snapshot.isAppOpenAt(DateTime.now())) {
        final eligible = episodesEligibleForSystemNotification(
          alerts: alerts,
          // Scheduled episodes get their own OS notification on the air date;
          // they are not added to [notified], which is persisted.
          alreadyNotifiedEpisodeIds: {
            ...notified,
            ...snapshot.scheduledEpisodeIds,
          },
          catalogueEpisodeIds: catalogueEpisodeIds,
        );
        if (eligible.isNotEmpty) {
          final now = DateTime.now();
          final candidateNotifiedAt = {
            ...notifiedAt,
            for (final id in eligible) id: now,
          };
          // A single notification, replaced each time with the new total.
          final shown = await notify(
            summarizeNotifiedEpisodes(
              episodeIds: candidateNotifiedAt.keys,
              alerts: alerts,
            ),
            silent: alertedThisRun,
          );
          // Episodes of a notification not shown (e.g. notifications off)
          // stay eligible, so a later block or run can still alert for them.
          if (shown) {
            notifiedAt = candidateNotifiedAt;
            alertedThisRun = true;
            // Drop IDs that are no longer in the current alert snapshot.
            final activeIds = {
              for (final alert in alerts) ...alertEpisodeIds(alert),
            };
            notified = {...notified, ...eligible}
              ..removeWhere((id) => !activeIds.contains(id));
          }
        }
      }

      await outbox.save(
        alerts: alerts,
        checkedAt: DateTime.now(),
        notifiedEpisodeIds: notified,
        notifiedAt: notifiedAt,
        resumeAfterShowId: block.last.id,
        taskKind: taskKind,
      );
    }
  }
}
