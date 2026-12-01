/// An episode of a followed show that has not aired yet.
class UpcomingEpisode {
  final int showId;
  final String showTitle;
  final int episodeId;
  final int seasonNumber;
  final int episodeNumber;
  final String episodeName;
  final DateTime airDate;

  const UpcomingEpisode({
    required this.showId,
    required this.showTitle,
    required this.episodeId,
    required this.seasonNumber,
    required this.episodeNumber,
    required this.episodeName,
    required this.airDate,
  });
}
