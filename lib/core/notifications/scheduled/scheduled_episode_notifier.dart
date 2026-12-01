import 'package:flutter/foundation.dart';

import '../../../data/models/catalogue_item.dart';
import '../../../data/repositories/user_data_store.dart';
import '../../../data/services/tmdb_service.dart';
import '../../constants/app_constants.dart';
import 'scheduled_episode_policy.dart';
import 'scheduled_episode_record.dart';
import 'scheduled_notification_gateway.dart';
import 'upcoming_episode.dart';

/// Summary fetch outcome for one followed show. [failed] means no usable data:
/// the show's stored notification must be kept, not cancelled.
typedef _ShowFetch = ({TvShow show, UpcomingEpisode? next, bool failed});

/// A notification that should be pending after the reconcile. [episode] is
/// null when it comes from a stored record (no data to schedule it again).
typedef _Desired = ({ScheduledEpisodeRecord record, UpcomingEpisode? episode});

/// Keeps the OS-scheduled episode notifications in line with the next
/// episode of every followed show.
class ScheduledEpisodeNotifier {
  ScheduledEpisodeNotifier({
    required TmdbService Function() tmdbService,
    required List<TvShow> Function() followedShows,
    required Set<int> Function() watchedEpisodeIds,
    required UserDataStore Function() userDataStore,
    required ScheduledNotificationGateway gateway,
    DateTime Function() clock = DateTime.now,
  })  : _tmdbService = tmdbService,
        _followedShows = followedShows,
        _watchedEpisodeIds = watchedEpisodeIds,
        _userDataStore = userDataStore,
        _gateway = gateway,
        _clock = clock;

  final TmdbService Function() _tmdbService;
  final List<TvShow> Function() _followedShows;
  final Set<int> Function() _watchedEpisodeIds;
  final UserDataStore Function() _userDataStore;
  final ScheduledNotificationGateway _gateway;
  final DateTime Function() _clock;

  Future<void>? _inFlight;
  bool _dirty = false;

  /// Never throws. Coalesces concurrent calls.
  ///
  /// A call during a run marks the state dirty and returns the in-flight
  /// future; that future completes only after one more run, so every caller
  /// sees its latest state applied. A burst of calls costs one extra run, and
  /// runs never overlap.
  Future<void> reschedule() {
    final inFlight = _inFlight;
    if (inFlight != null) {
      _dirty = true;
      return inFlight;
    }
    return _inFlight = _runUntilClean();
  }

  Future<void> _runUntilClean() async {
    try {
      do {
        _dirty = false;
        await _runSafely();
      } while (_dirty);
    } finally {
      // Cleared in the same step as the last dirty check: a call arriving
      // later starts a new run instead of joining a finished one.
      _inFlight = null;
    }
  }

  Future<void> _runSafely() async {
    try {
      await _reconcile();
    } catch (error, stackTrace) {
      debugPrint('Episode notification reschedule failed: $error\n$stackTrace');
    }
  }

  Future<void> _reconcile() async {
    final now = _clock();
    final fetches = await _fetchAll(_followedShows());
    final store = _userDataStore();
    final stored = await store.loadScheduledEpisodeRecords();
    final pending = await _gateway.pendingScheduledIds();

    final desired = _desiredNotifications(fetches, stored, pending, now);
    // Pending with the desired fire time: nothing to do for these.
    final upToDate = <int>{
      for (final entry in desired)
        if (pending.contains(entry.record.notificationId) &&
            stored.any((record) =>
                record.notificationId == entry.record.notificationId &&
                record.fireAt == entry.record.fireAt))
          entry.record.notificationId,
    };

    // A pending id whose air date moved is cancelled, then scheduled again.
    for (final id in pending.difference(upToDate)) {
      await _gateway.cancelScheduled(id);
    }

    final saved = <ScheduledEpisodeRecord>[];
    for (final (:record, :episode) in desired) {
      final isScheduled = upToDate.contains(record.notificationId) ||
          (episode != null &&
              await _gateway.scheduleEpisode(episode, record.fireAt));
      if (isScheduled) saved.add(record);
    }
    // Flushing to disk is left to the caller's flush policy.
    await store.saveScheduledEpisodeRecords(saved);
  }

  /// Bounded parallelism, like the new-episode check.
  Future<List<_ShowFetch>> _fetchAll(List<TvShow> shows) async {
    final tmdb = _tmdbService();
    const concurrency = AppConstants.episodeCheckConcurrency;
    final fetches = <_ShowFetch>[];
    for (var start = 0; start < shows.length; start += concurrency) {
      final end = (start + concurrency).clamp(0, shows.length);
      fetches.addAll(
        await Future.wait([
          for (var index = start; index < end; index++)
            _fetchShow(tmdb, shows[index]),
        ]),
      );
    }
    return fetches;
  }

  Future<_ShowFetch> _fetchShow(TmdbService tmdb, TvShow show) async {
    try {
      // No forceRefresh: the foreground refresh has just refreshed the cache.
      final summary = await tmdb.getTvShowSummary(show.id);
      // Null means no data at all (e.g. missing API key), not "no next episode".
      if (summary == null) return (show: show, next: null, failed: true);
      final next = summary.nextEpisode;
      return (
        show: show,
        next: next == null
            ? null
            : UpcomingEpisode(
                showId: show.id,
                showTitle: show.title,
                episodeId: next.episodeId,
                seasonNumber: next.seasonNumber,
                episodeNumber: next.episodeNumber,
                episodeName: next.name,
                airDate: next.airDate,
              ),
        failed: false,
      );
    } catch (error) {
      // ApiException or anything else: only this show is affected.
      debugPrint('Episode summary of show ${show.id} unavailable: $error');
      return (show: show, next: null, failed: true);
    }
  }

  List<_Desired> _desiredNotifications(
    List<_ShowFetch> fetches,
    List<ScheduledEpisodeRecord> stored,
    Set<int> pending,
    DateTime now,
  ) {
    final watched = _watchedEpisodeIds();
    final fromSuccesses = episodesToSchedule(
      upcoming: [
        for (final fetch in fetches)
          if (fetch.next case final next?) next,
      ],
      watchedEpisodeIds: watched,
      now: now,
    );

    // A failed show keeps its stored notification only while still pending:
    // without fresh data there is no UpcomingEpisode to schedule it again.
    final failedShowIds = {
      for (final fetch in fetches)
        if (fetch.failed) fetch.show.id,
    };
    final keptFromFailures = [
      for (final record in stored)
        if (failedShowIds.contains(record.showId) &&
            record.fireAt.isAfter(now) &&
            !watched.contains(record.episodeId) &&
            pending.contains(record.notificationId))
          record,
    ];

    final desired = <_Desired>[
      for (final episode in fromSuccesses)
        (
          record: ScheduledEpisodeRecord(
            episodeId: episode.episodeId,
            showId: episode.showId,
            fireAt: scheduledFireAt(episode.airDate),
          ),
          episode: episode,
        ),
      for (final record in keptFromFailures) (record: record, episode: null),
    ]..sort((a, b) {
        final byFireTime = a.record.fireAt.compareTo(b.record.fireAt);
        return byFireTime != 0
            ? byFireTime
            : a.record.showId.compareTo(b.record.showId);
      });
    return desired.take(AppConstants.maxScheduledEpisodeNotifications).toList();
  }
}
