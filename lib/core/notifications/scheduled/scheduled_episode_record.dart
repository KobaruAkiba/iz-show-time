import 'scheduled_episode_policy.dart';

/// An episode notification handed to the OS, persisted so the background
/// check can skip it and a later reschedule can reconcile it.
class ScheduledEpisodeRecord {
  final int episodeId;
  final int showId;

  /// Local instant at which the OS delivers the notification.
  final DateTime fireAt;

  const ScheduledEpisodeRecord({
    required this.episodeId,
    required this.showId,
    required this.fireAt,
  });

  int get notificationId => scheduledEpisodeNotificationId(episodeId);

  Map<String, dynamic> toJson() => {
        'episodeId': episodeId,
        'showId': showId,
        'fireAt': fireAt.toIso8601String(),
      };

  factory ScheduledEpisodeRecord.fromJson(Map<String, dynamic> json) =>
      ScheduledEpisodeRecord(
        episodeId: (json['episodeId'] as num).toInt(),
        showId: (json['showId'] as num).toInt(),
        fireAt: DateTime.parse(json['fireAt'] as String),
      );
}
