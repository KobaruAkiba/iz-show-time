import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:iz_show_time_tracker/core/network/api_error.dart';
import 'package:iz_show_time_tracker/core/notifications/scheduled/scheduled_episode_notifier.dart';
import 'package:iz_show_time_tracker/core/notifications/scheduled/scheduled_episode_policy.dart';
import 'package:iz_show_time_tracker/core/notifications/scheduled/scheduled_episode_record.dart';
import 'package:iz_show_time_tracker/core/notifications/scheduled/scheduled_notification_gateway.dart';
import 'package:iz_show_time_tracker/core/notifications/scheduled/upcoming_episode.dart';
import 'package:iz_show_time_tracker/data/models/catalogue_item.dart';
import 'package:iz_show_time_tracker/data/models/tv_show_summary.dart';
import 'package:iz_show_time_tracker/data/services/tmdb_service.dart';

import '../support/fake_user_data_store.dart';

final _now = DateTime(2026, 12, 1, 12);

class _FakeGateway implements ScheduledNotificationGateway {
  Set<int> pending = {};
  Set<int> refusedEpisodeIds = {};
  final List<({UpcomingEpisode episode, DateTime fireAt})> scheduled = [];
  final List<int> cancelled = [];
  int pendingQueries = 0;

  @override
  Future<Set<int>> pendingScheduledIds() async {
    pendingQueries++;
    return Set<int>.from(pending);
  }

  @override
  Future<bool> scheduleEpisode(UpcomingEpisode episode, DateTime fireAt) async {
    if (refusedEpisodeIds.contains(episode.episodeId)) return false;
    scheduled.add((episode: episode, fireAt: fireAt));
    pending.add(scheduledEpisodeNotificationId(episode.episodeId));
    return true;
  }

  @override
  Future<void> cancelScheduled(int notificationId) async {
    cancelled.add(notificationId);
    pending.remove(notificationId);
  }
}

class _FakeTmdbService extends TmdbService {
  _FakeTmdbService() : super(cacheManager: null);

  final Map<int, TvShowSummary> summaries = {};
  final Set<int> failingShowIds = {};
  final List<int> requestedShowIds = [];
  final List<bool> forceRefreshFlags = [];

  /// When set, every fetch waits for it before answering.
  Completer<void>? gate;

  @override
  Future<TvShowSummary?> getTvShowSummary(
    int tvId, {
    bool forceRefresh = false,
  }) async {
    requestedShowIds.add(tvId);
    forceRefreshFlags.add(forceRefresh);
    final pendingGate = gate;
    if (pendingGate != null) await pendingGate.future;
    if (failingShowIds.contains(tvId)) {
      throw const ApiException(ApiErrorType.networkError, 'offline');
    }
    return summaries[tvId];
  }
}

class _FailingStore extends FakeUserDataStore {
  @override
  Future<List<ScheduledEpisodeRecord>> loadScheduledEpisodeRecords() =>
      Future.error(StateError('store closed'));

  @override
  Future<void> saveScheduledEpisodeRecords(
    List<ScheduledEpisodeRecord> records,
  ) =>
      Future.error(StateError('store closed'));
}

TvShowSummary _summaryWithNext({
  required int episodeId,
  required DateTime airDate,
  int seasonNumber = 1,
  int episodeNumber = 1,
  String name = 'Episode',
}) =>
    TvShowSummary(
      nextEpisode: (
        episodeId: episodeId,
        seasonNumber: seasonNumber,
        episodeNumber: episodeNumber,
        name: name,
        airDate: airDate,
      ),
    );

ScheduledEpisodeRecord _record({
  required int episodeId,
  required int showId,
  required DateTime airDate,
}) =>
    ScheduledEpisodeRecord(
      episodeId: episodeId,
      showId: showId,
      fireAt: scheduledFireAt(airDate),
    );

void main() {
  late _FakeTmdbService tmdb;
  late _FakeGateway gateway;
  late FakeUserDataStore store;
  late List<TvShow> followed;
  late Set<int> watched;

  ScheduledEpisodeNotifier buildNotifier({FakeUserDataStore? storeOverride}) =>
      ScheduledEpisodeNotifier(
        tmdbService: () => tmdb,
        followedShows: () => followed,
        watchedEpisodeIds: () => watched,
        userDataStore: () => storeOverride ?? store,
        gateway: gateway,
        clock: () => _now,
      );

  List<int> savedEpisodeIds() =>
      store.scheduledRecords.map((record) => record.episodeId).toList();

  setUp(() {
    tmdb = _FakeTmdbService();
    gateway = _FakeGateway();
    store = FakeUserDataStore();
    followed = [];
    watched = {};
  });

  test('schedules the next episode of each followed show', () async {
    followed = const [
      TvShow(id: 1, title: 'Show One'),
      TvShow(id: 2, title: 'Show Two'),
    ];
    tmdb.summaries[1] = _summaryWithNext(
      episodeId: 101,
      airDate: DateTime(2026, 12, 5),
      seasonNumber: 2,
      episodeNumber: 3,
    );
    tmdb.summaries[2] =
        _summaryWithNext(episodeId: 202, airDate: DateTime(2026, 12, 6));

    await buildNotifier().reschedule();

    expect(tmdb.forceRefreshFlags, everyElement(isFalse));
    expect(
      gateway.scheduled.map((entry) => entry.episode.episodeId),
      [101, 202],
    );
    final first = gateway.scheduled.first;
    expect(first.episode.showTitle, 'Show One');
    expect(first.episode.seasonNumber, 2);
    expect(first.episode.episodeNumber, 3);
    expect(first.fireAt, DateTime(2026, 12, 5, 18));
    expect(savedEpisodeIds(), [101, 202]);
    expect(store.scheduledRecords.first.showId, 1);
    expect(store.scheduledRecords.first.fireAt, DateTime(2026, 12, 5, 18));
  });

  test('cancels a pending notification whose episode is no longer upcoming',
      () async {
    followed = const [TvShow(id: 1, title: 'Show One')];
    store.scheduledRecords = [
      _record(episodeId: 99, showId: 1, airDate: DateTime(2026, 12, 3)),
    ];
    gateway.pending = {scheduledEpisodeNotificationId(99)};
    tmdb.summaries[1] =
        _summaryWithNext(episodeId: 101, airDate: DateTime(2026, 12, 10));

    await buildNotifier().reschedule();

    expect(gateway.cancelled, [scheduledEpisodeNotificationId(99)]);
    expect(gateway.scheduled.map((entry) => entry.episode.episodeId), [101]);
    expect(savedEpisodeIds(), [101]);
  });

  test('does not reschedule an already pending notification', () async {
    followed = const [TvShow(id: 1, title: 'Show One')];
    final airDate = DateTime(2026, 12, 5);
    store.scheduledRecords = [
      _record(episodeId: 101, showId: 1, airDate: airDate),
    ];
    gateway.pending = {scheduledEpisodeNotificationId(101)};
    tmdb.summaries[1] = _summaryWithNext(episodeId: 101, airDate: airDate);

    await buildNotifier().reschedule();

    expect(gateway.scheduled, isEmpty);
    expect(gateway.cancelled, isEmpty);
    expect(savedEpisodeIds(), [101]);
  });

  test('reschedules a pending notification whose air date moved', () async {
    followed = const [TvShow(id: 1, title: 'Show One')];
    store.scheduledRecords = [
      _record(episodeId: 101, showId: 1, airDate: DateTime(2026, 12, 5)),
    ];
    gateway.pending = {scheduledEpisodeNotificationId(101)};
    tmdb.summaries[1] =
        _summaryWithNext(episodeId: 101, airDate: DateTime(2026, 12, 12));

    await buildNotifier().reschedule();

    expect(gateway.scheduled.single.fireAt, DateTime(2026, 12, 12, 18));
    expect(store.scheduledRecords.single.fireAt, DateTime(2026, 12, 12, 18));
  });

  test('keeps the scheduled notification of a show whose summary failed',
      () async {
    followed = const [
      TvShow(id: 1, title: 'Show One'),
      TvShow(id: 2, title: 'Show Two'),
    ];
    store.scheduledRecords = [
      _record(episodeId: 202, showId: 2, airDate: DateTime(2026, 12, 6)),
    ];
    gateway.pending = {scheduledEpisodeNotificationId(202)};
    tmdb.summaries[1] =
        _summaryWithNext(episodeId: 101, airDate: DateTime(2026, 12, 5));
    tmdb.failingShowIds.add(2);

    await buildNotifier().reschedule();

    expect(gateway.cancelled, isEmpty);
    expect(gateway.scheduled.map((entry) => entry.episode.episodeId), [101]);
    expect(gateway.pending, contains(scheduledEpisodeNotificationId(202)));
    expect(savedEpisodeIds(), [101, 202]);
  });

  test('does not save a record the OS refused to schedule', () async {
    followed = const [
      TvShow(id: 1, title: 'Show One'),
      TvShow(id: 2, title: 'Show Two'),
    ];
    tmdb.summaries[1] =
        _summaryWithNext(episodeId: 101, airDate: DateTime(2026, 12, 5));
    tmdb.summaries[2] =
        _summaryWithNext(episodeId: 202, airDate: DateTime(2026, 12, 6));
    gateway.refusedEpisodeIds = {101};

    await buildNotifier().reschedule();

    expect(gateway.scheduled.map((entry) => entry.episode.episodeId), [202]);
    expect(savedEpisodeIds(), [202]);
  });

  test('a call during a run triggers exactly one more run', () async {
    followed = const [TvShow(id: 1, title: 'Show One')];
    tmdb.summaries[1] =
        _summaryWithNext(episodeId: 101, airDate: DateTime(2026, 12, 5));
    tmdb.summaries[2] =
        _summaryWithNext(episodeId: 202, airDate: DateTime(2026, 12, 6));
    final gate = Completer<void>();
    tmdb.gate = gate;
    final notifier = buildNotifier();

    final first = notifier.reschedule();
    await pumpEventQueue();
    expect(tmdb.requestedShowIds, [1]);

    // The user follows a new show while the first run is still fetching.
    followed = const [
      TvShow(id: 1, title: 'Show One'),
      TvShow(id: 2, title: 'Show Two'),
    ];
    final second = notifier.reschedule();
    final third = notifier.reschedule();
    await pumpEventQueue();
    // Never two runs in parallel: nothing new was fetched yet.
    expect(tmdb.requestedShowIds, [1]);

    gate.complete();
    await Future.wait([first, second, third]);

    expect(gateway.pendingQueries, 2);
    expect(tmdb.requestedShowIds, [1, 1, 2]);
    expect(savedEpisodeIds(), [101, 202]);
  });

  test('never throws when the store fails', () async {
    followed = const [TvShow(id: 1, title: 'Show One')];
    tmdb.summaries[1] =
        _summaryWithNext(episodeId: 101, airDate: DateTime(2026, 12, 5));
    final notifier = buildNotifier(storeOverride: _FailingStore());

    await expectLater(notifier.reschedule(), completes);
    // A failed run does not leave the notifier stuck.
    await expectLater(notifier.reschedule(), completes);
    expect(tmdb.requestedShowIds, [1, 1]);
  });
}
