import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iz_show_time_tracker/core/notifications/notification_service.dart';
import 'package:iz_show_time_tracker/core/notifications/scheduled/scheduled_episode_policy.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  NotificationResponse responseWithId(int? id) => NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotification,
        id: id,
      );

  test('recognizes a tap on the new episodes notification', () {
    expect(
      NotificationService.isNewEpisodesResponse(responseWithId(1)),
      isTrue,
    );
    expect(
      NotificationService.isNewEpisodesResponse(responseWithId(2)),
      isFalse,
    );
    expect(
      NotificationService.isNewEpisodesResponse(responseWithId(null)),
      isFalse,
    );
  });

  test('a tap on a scheduled episode notification opens Home', () {
    expect(
      NotificationService.isNewEpisodesResponse(
        responseWithId(scheduledEpisodeNotificationId(42)),
      ),
      isTrue,
    );
  });

  test('an id below the scheduled range is not a new episodes tap', () {
    expect(
      NotificationService.isNewEpisodesResponse(
        responseWithId(scheduledEpisodeNotificationId(0) - 1),
      ),
      isFalse,
    );
  });

  test('scheduled notifications use a time zone named UTC', () {
    final fireAt = DateTime(2026, 12, 3, 18);

    final scheduled = tz.TZDateTime.from(
      fireAt,
      NotificationService.scheduleLocation,
    );

    expect(NotificationService.scheduleLocation.name, 'UTC');
    expect(scheduled.millisecondsSinceEpoch, fireAt.millisecondsSinceEpoch);
  });
}
