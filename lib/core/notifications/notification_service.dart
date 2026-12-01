import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../data/repositories/user_data_store.dart';
import '../../l10n/l10n.dart';
import 'new_episodes_notification_text.dart';
import 'new_episodes_summary.dart';
import 'notification_permission_preprompt.dart';
import 'scheduled/scheduled_episode_policy.dart';
import 'scheduled/scheduled_notification_gateway.dart';
import 'scheduled/upcoming_episode.dart';

/// Sends local system notifications for newly detected TV episodes.
///
/// The summary notification is posted from native background scheduling. The
/// app also schedules per-episode notifications from the UI isolate, so the OS
/// delivers them on the air date without running app code.
class NotificationService implements ScheduledNotificationGateway {
  static final NotificationService _instance = NotificationService._internal();

  factory NotificationService() => _instance;

  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  static const int _newEpisodesNotificationId = 1;
  // Channel id bumped so Android applies high importance (immutable after create).
  static const String _channelId = 'new_episodes_v2';

  Future<void> initialize({
    UserDataStore? userDataStore,
    GlobalKey<NavigatorState>? navigatorKey,
    bool requestPermissions = true,
    VoidCallback? onNewEpisodesTap,
  }) async {
    if (_initialized) return;

    final l10n = AppL10n.current;
    // Delay Darwin permission prompts until after the in-app rationale.
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    final initSettings = InitializationSettings(
      android: const AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: darwinSettings,
      macOS: darwinSettings,
      linux: LinuxInitializationSettings(defaultActionName: l10n.actionOpen),
      windows: WindowsInitializationSettings(
        appName: l10n.appTitle,
        appUserModelId: 'com.izshowtime.tracker',
        guid: '6f8d2b1a-4c3e-4a5b-9d0e-1f2a3b4c5d6e',
      ),
    );

    await _plugin.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (response) {
        if (isNewEpisodesResponse(response)) onNewEpisodesTap?.call();
      },
    );
    _initialized = true;
    if (!requestPermissions) return;
    // Do not await permission prompts before/during early startup.
    unawaited(
      _requestPermissions(
        userDataStore: userDataStore,
        navigatorKey: navigatorKey,
      ),
    );
  }

  /// Zone handed to the plugin for scheduled dates. Named 'UTC' because iOS
  /// and Android both recognise it, unlike the 'Etc/UTC' of `tz.UTC`; no tz
  /// database is needed.
  @visibleForTesting
  static final tz.Location scheduleLocation = tz.Location(
    'UTC',
    [tz.minTime],
    [0],
    [tz.TimeZone.UTC],
  );

  @visibleForTesting
  static bool isNewEpisodesResponse(NotificationResponse response) {
    final id = response.id;
    if (id == null) return false;
    return id == _newEpisodesNotificationId ||
        isScheduledEpisodeNotificationId(id);
  }

  /// Whether the OS currently lets the app post notifications.
  Future<bool> areNotificationsEnabled() {
    return _notificationsAlreadyEnabled(
      android: _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>(),
      ios: _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>(),
      macOs: _plugin.resolvePlatformSpecificImplementation<
          MacOSFlutterLocalNotificationsPlugin>(),
    );
  }

  /// Shows the OS permission prompt (no in-app rationale) and returns the
  /// resulting state. The OS may skip the prompt after an earlier denial.
  Future<bool> requestPermission() async {
    await _requestPermissions();
    return areNotificationsEnabled();
  }

  Future<void> _requestPermissions({
    UserDataStore? userDataStore,
    GlobalKey<NavigatorState>? navigatorKey,
  }) async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    final macOs = _plugin.resolvePlatformSpecificImplementation<
        MacOSFlutterLocalNotificationsPlugin>();

    if (android == null && ios == null && macOs == null) return;

    if (await _notificationsAlreadyEnabled(
      android: android,
      ios: ios,
      macOs: macOs,
    )) {
      return;
    }

    if (userDataStore != null && navigatorKey != null) {
      final proceed = await showNotificationPermissionPrePrompt(
        userDataStore: userDataStore,
        navigatorKey: navigatorKey,
      );
      if (!proceed) return;
    }

    if (android != null) {
      await android.requestNotificationsPermission();
      return;
    }

    if (ios != null) {
      await ios.requestPermissions(alert: true, badge: true, sound: true);
      return;
    }

    await macOs!.requestPermissions(alert: true, badge: true, sound: true);
  }

  Future<bool> _notificationsAlreadyEnabled({
    AndroidFlutterLocalNotificationsPlugin? android,
    IOSFlutterLocalNotificationsPlugin? ios,
    MacOSFlutterLocalNotificationsPlugin? macOs,
  }) async {
    if (android != null) {
      return await android.areNotificationsEnabled() ?? false;
    }

    if (ios != null) {
      final options = await ios.checkPermissions();
      return options?.isEnabled ?? false;
    }

    if (macOs != null) {
      final options = await macOs.checkPermissions();
      return options?.isEnabled ?? false;
    }

    return false;
  }

  /// Shows the new episodes notification for [summary]. Returns `false` when
  /// it was not shown: service not initialized, nothing to count,
  /// notifications disabled by the OS, or a plugin error.
  Future<bool> showNewEpisodesNotification({
    required NewEpisodesSummary summary,
    bool silent = false,
  }) async {
    if (!_initialized || summary.episodeCount <= 0) return false;

    final l10n = AppL10n.current;
    final title = l10n.notificationTitle;
    final body = newEpisodesNotificationBody(l10n, summary);

    final details = _notificationDetails(l10n, body: body, silent: silent);

    try {
      if (!await areNotificationsEnabled()) return false;
      await _plugin.show(
        id: _newEpisodesNotificationId,
        title: title,
        body: body,
        notificationDetails: details,
      );
      return true;
    } catch (error, stackTrace) {
      debugPrint(
        'Failed to show new episodes notification: $error\n$stackTrace',
      );
      return false;
    }
  }

  /// Same channel and look for the summary and the scheduled notifications.
  NotificationDetails _notificationDetails(
    AppLocalizations l10n, {
    required String body,
    bool silent = false,
  }) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        l10n.notificationChannelName,
        channelDescription: l10n.notificationChannelDescription,
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        silent: silent,
        // Expanded, the notification shows the whole body.
        styleInformation: BigTextStyleInformation(body),
      ),
      iOS: DarwinNotificationDetails(presentSound: !silent),
      macOS: DarwinNotificationDetails(presentSound: !silent),
      linux: const LinuxNotificationDetails(),
      windows: const WindowsNotificationDetails(),
    );
  }

  @override
  Future<Set<int>> pendingScheduledIds() async {
    if (!_initialized) return const {};

    try {
      final pending = await _plugin.pendingNotificationRequests();
      return {
        for (final request in pending)
          if (isScheduledEpisodeNotificationId(request.id)) request.id,
      };
    } catch (error, stackTrace) {
      debugPrint('Failed to list scheduled notifications: $error\n$stackTrace');
      return const {};
    }
  }

  @override
  Future<bool> scheduleEpisode(UpcomingEpisode episode, DateTime fireAt) async {
    if (!_initialized) return false;

    final l10n = AppL10n.current;
    final body = l10n.scheduledEpisodeNotificationBody(
      episode.showTitle,
      episode.seasonNumber,
      episode.episodeNumber,
    );

    try {
      await _plugin.zonedSchedule(
        id: scheduledEpisodeNotificationId(episode.episodeId),
        title: l10n.scheduledEpisodeNotificationTitle,
        body: body,
        // The instant is absolute: UTC avoids needing the tz database.
        scheduledDate: tz.TZDateTime.from(fireAt, scheduleLocation),
        notificationDetails: _notificationDetails(l10n, body: body),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
      return true;
    } catch (error, stackTrace) {
      debugPrint(
        'Failed to schedule episode ${episode.episodeId}: $error\n$stackTrace',
      );
      return false;
    }
  }

  @override
  Future<void> cancelScheduled(int notificationId) async {
    if (!_initialized) return;

    try {
      await _plugin.cancel(id: notificationId);
    } catch (error, stackTrace) {
      debugPrint(
        'Failed to cancel scheduled notification $notificationId: '
        '$error\n$stackTrace',
      );
    }
  }

  /// Removes the new episodes notification from the tray, if shown.
  Future<void> cancelNewEpisodesNotification() async {
    if (!_initialized) return;

    try {
      await _plugin.cancel(id: _newEpisodesNotificationId);
    } catch (error, stackTrace) {
      debugPrint(
        'Failed to cancel new episodes notification: $error\n$stackTrace',
      );
    }
  }
}
