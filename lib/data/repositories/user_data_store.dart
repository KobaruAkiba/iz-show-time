import '../../core/notifications/scheduled/scheduled_episode_record.dart';
import '../models/catalogue_item.dart';
import '../models/new_episode_alert.dart';
import '../models/watch_record.dart';
import 'background_check_outbox.dart';
import 'watchlist_store.dart';

/// Persists catalogue items and watch history on device.
abstract class UserDataStore implements WatchlistStore {
  Future<void> open();

  /// Exports user-managed data to a portable backup payload.
  Future<Map<String, dynamic>> exportBackupData();

  /// Restores user-managed data from a portable backup payload.
  Future<void> importBackupData(Map<String, dynamic> data);

  Future<List<CatalogueItem>> loadCatalogue();

  Future<void> saveCatalogueItem(CatalogueItem item);

  Future<void> removeCatalogueItem(CatalogueItem item);

  Future<List<WatchRecord>> loadWatchHistory();

  Future<void> saveWatchRecord(WatchRecord record);

  /// Persists many watch records in one box write (no per-item disk flush).
  Future<void> saveWatchRecords(Iterable<WatchRecord> records);

  Future<void> removeWatchRecord(String watchKey);

  /// Removes many watch records in one box write (no per-item disk flush).
  Future<void> removeWatchRecords(Iterable<String> watchKeys);

  Future<List<NewEpisodeAlert>> loadNewEpisodeAlerts();

  Future<void> saveNewEpisodeAlerts(List<NewEpisodeAlert> alerts);

  Future<DateTime?> loadLastEpisodeCheckAt();

  Future<void> saveLastEpisodeCheckAt(DateTime checkedAt);

  Future<bool> loadAppInForeground();

  Future<void> saveAppInForeground(bool isInForeground);

  /// Episode IDs that already triggered a system notification.
  Future<Set<int>> loadNotifiedEpisodeIds();

  Future<void> saveNotifiedEpisodeIds(Set<int> episodeIds);

  /// Episode notifications currently scheduled with the OS.
  Future<List<ScheduledEpisodeRecord>> loadScheduledEpisodeRecords();

  Future<void> saveScheduledEpisodeRecords(
    List<ScheduledEpisodeRecord> records,
  );

  /// Latest result left by the background episode check, if any.
  Future<BackgroundCheckResult?> loadBackgroundCheckResult();

  /// Whether the in-app notification permission rationale was already shown.
  Future<bool> loadNotificationPermissionPrePromptShown();

  Future<void> saveNotificationPermissionPrePromptShown(bool shown);

  /// App theme preference: `system`, `light`, or `dark`. Null means system.
  Future<String?> loadThemeMode();

  Future<void> saveThemeMode(String themeMode);

  /// Whether total watch time is hidden in the catalogue. Missing means false.
  Future<bool> loadHideWatchTime();

  Future<void> saveHideWatchTime(bool hidden);

  /// Last purge of non-catalogue TMDB caches (API Terms of Use).
  Future<DateTime?> loadLastTmdbCachePurgeAt();

  Future<void> saveLastTmdbCachePurgeAt(DateTime purgedAt);

  /// Whether bookmark-only shows were already moved to the watchlist.
  /// Missing means false.
  Future<bool> loadWatchlistMigrationDone();

  Future<void> saveWatchlistMigrationDone();

  /// Forces durable write of pending box changes to disk.
  Future<void> flush();

  Future<void> clearAll();

  Future<void> close();
}
