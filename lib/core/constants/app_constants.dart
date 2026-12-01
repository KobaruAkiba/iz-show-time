/// Application-wide constants for configuration
class AppConstants {
  // API and Network settings
  /// Covers DNS + TCP + TLS. Short enough that a stuck handshake is retried
  /// quickly, long enough for slow mobile networks (EDGE, roaming).
  static const Duration connectionTimeout = Duration(seconds: 10);

  /// Max silence between response chunks, not a total duration: TMDB payloads
  /// are a few KB, so 15s without data means the connection is dead.
  static const Duration receiveTimeout = Duration(seconds: 15);

  /// After this delay while a request is still in flight, show slow-connection UI
  /// (banner / inline hint) so slow networks feel intentional rather than frozen.
  static const Duration slowConnectionThreshold = Duration(seconds: 4);

  /// Max shows checked in parallel by the new-episode check.
  static const int episodeCheckConcurrency = 4;

  /// Shows checked between two saves of the background episode check: a run
  /// cut short by the OS keeps what the completed blocks found.
  static const int episodeCheckBlockSize = 8;

  /// Time a periodic background check may spend starting new blocks. iOS
  /// gives a `BGAppRefreshTask` about 30 s and the plugin does not complete
  /// the task on expiration, so overrunning ends the app and cuts future runs.
  static const Duration periodicBackgroundCheckBudget = Duration(seconds: 20);

  /// Waits before retrying a request that timed out or could not connect.
  /// Short, so going offline is still reported within a couple of seconds.
  static const List<Duration> connectionRetryDelays = [
    Duration(milliseconds: 400),
    Duration(milliseconds: 1200),
  ];

  /// Retries after the first HTTP 429 before returning [ApiErrorType.rateLimit].
  static const int tmdbMaxRateLimitRetries = 5;

  /// Upper bound for Retry-After / backoff delay between 429 retries.
  static const Duration tmdbRateLimitRetryMaxDelay = Duration(seconds: 30);

  static const int defaultCacheTTLMinutes = 60;

  // Cache TTL settings for different data types (in minutes)
  static const int movieDetailsCacheTTL = 1440 * 30; // 30 days
  static const int tvCacheTTL = 720; // 12 hours
  static const int tvDetailsCacheTTL = 1440 * 30; // 30 days
  static const int searchCacheTTL = 120; // 2 hours
  static const int episodeCacheTTL = 1440; // 24 hours

  // Notification / background episode-check settings
  static const int notificationCheckIntervalHours = 2;

  /// System notifications are raised only for episodes aired one to this
  /// many days ago; older ones stay in Continue Watching without notifying.
  /// Episodes aired today wait until the next day, since TMDB air dates
  /// carry no time of day.
  static const int notificationRecentAirDays = 7;

  /// Local hour at which an upcoming episode's notification is scheduled on
  /// its air date (TMDB air dates carry no time of day).
  static const int scheduledNotificationHour = 18;

  /// Episodes airing further than this many calendar days away are not
  /// scheduled yet; a later app open picks them up.
  static const int scheduledNotificationHorizonDays = 30;

  /// Cap on scheduled episode notifications: iOS keeps at most 64 pending
  /// local notifications per app.
  static const int maxScheduledEpisodeNotifications = 50;

  /// Id of a scheduled episode notification is this base plus the episode id.
  /// Id 1 stays reserved for the new-episodes summary notification.
  static const int scheduledNotificationIdBase = 1000000000;

  /// First WorkManager run after registration (Android minimum ~15 minutes).
  static const int notificationCheckInitialDelayMinutes = 15;

  /// On resume, the in-app refresh runs only when the last one is older than
  /// this: the periodic timer does not fire while the app is suspended.
  static const Duration resumeRefreshMinInterval = Duration(minutes: 15);

  /// How often the open app refreshes its foreground heartbeat.
  static const Duration appForegroundHeartbeatInterval = Duration(minutes: 5);

  /// A foreground flag whose heartbeat is older than this is left over from a
  /// crash or a kill: the background check treats the app as closed.
  static const Duration appForegroundHeartbeatStaleAfter =
      Duration(minutes: 15);

  /// Initial / incremental page size for lazy-loaded lists.
  static const int listPageSize = 15;

  /// Delay after typing stops before calling the search API.
  static const int searchDebounceDelayMs = 1000;

  /// Minimum gap between Home pull-to-refresh network calls.
  static const Duration homeRefreshCooldown = Duration(seconds: 2);

  /// Public PayPal.Me donation link (not a secret — safe to ship in the app).
  static const String paypalDonateUrl = 'https://paypal.me/MirkoCorba';

  /// Official TMDB site (attribution / logos & branding).
  static const String tmdbHomeUrl = 'https://www.themoviedb.org';
}
