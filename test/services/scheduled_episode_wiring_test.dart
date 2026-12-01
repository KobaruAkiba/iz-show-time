import 'package:flutter_test/flutter_test.dart';
import 'package:iz_show_time_tracker/core/notifications/scheduled/scheduled_episode_policy.dart';
import 'package:iz_show_time_tracker/core/notifications/scheduled/scheduled_notification_gateway.dart';
import 'package:iz_show_time_tracker/core/notifications/scheduled/upcoming_episode.dart';
import 'package:iz_show_time_tracker/core/services/app_services.dart';
import 'package:iz_show_time_tracker/data/models/catalogue_item.dart';
import 'package:iz_show_time_tracker/data/models/episode_model.dart';
import 'package:iz_show_time_tracker/data/models/media_details.dart';
import 'package:iz_show_time_tracker/data/models/tv_show_summary.dart';
import 'package:iz_show_time_tracker/data/services/tmdb_service.dart';

import '../support/fake_user_data_store.dart';

const _show = TvShow(id: 4001, title: 'Scheduled Show');
const _episodeId = 5001;
final _notificationId = scheduledEpisodeNotificationId(_episodeId);

class _FakeGateway implements ScheduledNotificationGateway {
  final Set<int> pending = {};
  final List<int> scheduledIds = [];
  final List<int> cancelledIds = [];

  @override
  Future<Set<int>> pendingScheduledIds() async => Set<int>.from(pending);

  @override
  Future<bool> scheduleEpisode(UpcomingEpisode episode, DateTime fireAt) async {
    final id = scheduledEpisodeNotificationId(episode.episodeId);
    scheduledIds.add(id);
    pending.add(id);
    return true;
  }

  @override
  Future<void> cancelScheduled(int notificationId) async {
    cancelledIds.add(notificationId);
    pending.remove(notificationId);
  }
}

/// Every show airs [_episodeId] in three days.
class _NextEpisodeTmdbService extends TmdbService {
  _NextEpisodeTmdbService() : super(cacheManager: null);

  @override
  Future<TvShowSummary?> getTvShowSummary(
    int tvId, {
    bool forceRefresh = false,
  }) async {
    final today = DateTime.now();
    return TvShowSummary(
      numberOfSeasons: 1,
      nextEpisode: (
        episodeId: _episodeId,
        seasonNumber: 1,
        episodeNumber: 2,
        name: 'Next',
        airDate: DateTime(today.year, today.month, today.day + 3),
      ),
    );
  }

  @override
  Future<MediaDetails?> getMediaDetails(CatalogueItem item) async =>
      MediaDetails(title: item.title, numberOfSeasons: 1, isFilm: false);

  @override
  Future<List<EpisodeModel>> getSeasonEpisodes({
    required int tvId,
    required int seasonNumber,
    bool forceRefresh = false,
  }) async =>
      const [];
}

/// Lets the reschedules started with `unawaited` run to completion: the
/// fakes only use microtasks, so a few event-loop turns are enough.
Future<void> _settleReschedule() async {
  for (var turn = 0; turn < 5; turn++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppServices scheduled episode notifications', () {
    late AppServices appServices;
    late FakeUserDataStore store;
    late _FakeGateway gateway;

    setUp(() async {
      appServices = AppServices();
      store = FakeUserDataStore()
        ..catalogue.add(_show.withFollowed(true))
        // Keeps the zero-episode followed show in the catalogue.
        ..watchlistMigrationDone = true;
      gateway = _FakeGateway();
      final previousTmdb = appServices.tmdbService;
      final previousGateway = appServices.scheduledNotificationGateway;
      addTearDown(() {
        appServices
          ..tmdbService = previousTmdb
          ..scheduledNotificationGateway = previousGateway;
      });
      appServices
        ..tmdbService = _NextEpisodeTmdbService()
        ..scheduledNotificationGateway = gateway;
      await appServices.initialize(userDataStore: store);

      await appServices.refreshNewEpisodeAlertsFromNetwork();
    });

    test('a refresh schedules the next episode of a followed show', () {
      expect(gateway.scheduledIds, [_notificationId]);
      expect(store.scheduledRecords.map((record) => record.episodeId), [
        _episodeId,
      ]);
    });

    test('unfollowing the show cancels its notification', () async {
      await appServices.toggleFollowed(_show.id);
      final flushesBefore = store.flushCount;
      await _settleReschedule();

      expect(gateway.cancelledIds, [_notificationId]);
      expect(store.scheduledRecords, isEmpty);
      // toggleFollowed is not deferred: the records saved later are flushed.
      expect(store.flushCount, greaterThan(flushesBefore));
    });

    test('removing the show from the catalogue cancels its notification',
        () async {
      await appServices.removeFromCatalogue(_show);
      await _settleReschedule();

      expect(gateway.cancelledIds, [_notificationId]);
      expect(store.scheduledRecords, isEmpty);
    });

    test('registering the episode as watched cancels its notification',
        () async {
      // Released before 18:00 of its air date: it is catalogued while its
      // scheduled notification is still pending.
      final episode = EpisodeModel.fromJson({
        'id': _episodeId,
        'season_number': 1,
        'episode_number': 2,
        'name': 'Next',
        'air_date': '2020-01-01',
        'runtime': 40,
      });

      await appServices.markEpisodeWatched(show: _show, episode: episode);
      await _settleReschedule();

      expect(gateway.cancelledIds, [_notificationId]);
      expect(store.scheduledRecords, isEmpty);
    });
  });
}
