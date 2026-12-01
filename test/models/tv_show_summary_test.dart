import 'package:flutter_test/flutter_test.dart';
import 'package:iz_show_time_tracker/data/models/tv_show_summary.dart';

void main() {
  group('TvShowSummary.nextEpisode', () {
    test('parses next_episode_to_air', () {
      final summary = TvShowSummary.fromTmdbJson({
        'next_episode_to_air': {
          'id': 555,
          'season_number': 2,
          'episode_number': 5,
          'name': 'The Return',
          'air_date': '2026-12-10',
        },
      });

      expect(summary.nextEpisode?.episodeId, 555);
      expect(summary.nextEpisode?.seasonNumber, 2);
      expect(summary.nextEpisode?.episodeNumber, 5);
      expect(summary.nextEpisode?.name, 'The Return');
      expect(summary.nextEpisode?.airDate, DateTime(2026, 12, 10));
      expect(summary.nextEpisodeAirDate, '2026-12-10');
    });

    test('uses an empty name when the name is missing', () {
      final summary = TvShowSummary.fromTmdbJson({
        'next_episode_to_air': {
          'id': 1,
          'season_number': 1,
          'episode_number': 1,
          'air_date': '2026-12-10',
        },
      });

      expect(summary.nextEpisode?.name, '');
    });

    test('is null without id or a valid air date', () {
      expect(
        TvShowSummary.fromTmdbJson({'next_episode_to_air': null}).nextEpisode,
        isNull,
      );
      expect(
        TvShowSummary.fromTmdbJson({
          'next_episode_to_air': {
            'id': 1,
            'season_number': 1,
            'episode_number': 1,
            'air_date': '',
          },
        }).nextEpisode,
        isNull,
      );
      expect(
        TvShowSummary.fromTmdbJson({
          'next_episode_to_air': {
            'id': 1,
            'season_number': 1,
            'episode_number': 1,
            'air_date': 'not-a-date',
          },
        }).nextEpisode,
        isNull,
      );
      expect(
        TvShowSummary.fromTmdbJson({
          'next_episode_to_air': {
            'season_number': 1,
            'episode_number': 1,
            'air_date': '2026-12-10',
          },
        }).nextEpisode,
        isNull,
      );
    });
  });
}
