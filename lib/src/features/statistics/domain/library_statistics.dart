// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import '../../../graphql/__generated__/schema.graphql.dart';
import '../../manga_book/domain/manga/manga_model.dart';

/// Library-wide numbers for the Statistics screen, grouped like Mihon's:
/// overview, titles, chapters and trackers.
class LibraryStatistics {
  const LibraryStatistics({
    required this.libraryCount,
    required this.completedCount,
    required this.unreadChapterCount,
    required this.globalUpdateCount,
    required this.startedCount,
    required this.localCount,
    required this.totalChapterCount,
    required this.readChapterCount,
    required this.downloadedChapterCount,
    required this.trackedCount,
    required this.trackerMeanScore,
    required this.trackersUsedCount,
    required this.personalMeanScore,
    required this.scoredCount,
  });

  /// Series in the library.
  final int libraryCount;

  /// Series whose source marks them completed (or publishing finished) and
  /// that have nothing unread.
  final int completedCount;

  /// Chapters not read yet, across the library.
  final int unreadChapterCount;

  /// Series the global update checks (update strategy "always").
  final int globalUpdateCount;

  /// Series with at least one chapter read.
  final int startedCount;

  /// Series from the server's Local source.
  final int localCount;

  final int totalChapterCount;
  final int readChapterCount;
  final int downloadedChapterCount;

  /// Series bound to at least one tracker.
  final int trackedCount;

  /// Mean tracker score out of 10 over tracked series with a score; null
  /// when none is scored.
  final double? trackerMeanScore;

  /// Distinct trackers holding at least one of the library's series.
  final int trackersUsedCount;

  /// Mean of the personal 0-10 scores set in Tsumiru; null when none is set.
  final double? personalMeanScore;

  /// Series with a personal score.
  final int scoredCount;
}

/// Computes [LibraryStatistics] for [library].
///
/// [trackerScales] maps tracker id to its maximum score, so each tracker's
/// score is put on a 10-point scale before averaging; a tracker missing from
/// the map is assumed to score out of 10. Like Mihon, a series with several
/// scored trackers counts once, with the mean of its scores.
LibraryStatistics computeLibraryStatistics(
  List<MangaDto> library, {
  Map<int, double> trackerScales = const {},
}) {
  var completed = 0;
  var unread = 0;
  var globalUpdate = 0;
  var started = 0;
  var local = 0;
  var totalChapters = 0;
  var readChapters = 0;
  var downloaded = 0;
  var tracked = 0;
  final trackersUsed = <int>{};
  var trackerScoreSum = 0.0;
  var trackerScored = 0;
  var personalSum = 0.0;
  var personalScored = 0;

  for (final manga in library) {
    final total = manga.chapters.totalCount;
    final unreadCount = manga.user.unreadCount;
    final read = (total - unreadCount).clamp(0, total);
    totalChapters += total;
    unread += unreadCount;
    readChapters += read;
    downloaded += manga.user.downloadCount;
    final finished =
        manga.status == Enum$MangaStatus.COMPLETED ||
        manga.status == Enum$MangaStatus.PUBLISHING_FINISHED;
    if (finished && unreadCount == 0) {
      completed++;
    }
    if (manga.updateStrategy == Enum$UpdateStrategy.ALWAYS_UPDATE) {
      globalUpdate++;
    }
    if (read > 0 || manga.user.lastReadChapter != null) started++;
    if (manga.isLocalSource) local++;

    final records = manga.trackRecords.nodes;
    if (records.isNotEmpty) {
      tracked++;
      final scores = <double>[];
      for (final record in records) {
        trackersUsed.add(record.trackerId);
        final score = record.score;
        if (score <= 0) continue;
        final scale = trackerScales[record.trackerId] ?? 10;
        if (scale <= 0) continue;
        scores.add((score / scale * 10).clamp(0, 10).toDouble());
      }
      if (scores.isNotEmpty) {
        trackerScoreSum += scores.reduce((a, b) => a + b) / scores.length;
        trackerScored++;
      }
    }

    final personal = manga.metaData.personalScore;
    if (personal > 0) {
      personalSum += personal;
      personalScored++;
    }
  }

  return LibraryStatistics(
    libraryCount: library.length,
    completedCount: completed,
    unreadChapterCount: unread,
    globalUpdateCount: globalUpdate,
    startedCount: started,
    localCount: local,
    totalChapterCount: totalChapters,
    readChapterCount: readChapters,
    downloadedChapterCount: downloaded,
    trackedCount: tracked,
    trackerMeanScore: trackerScored == 0
        ? null
        : trackerScoreSum / trackerScored,
    trackersUsedCount: trackersUsed.length,
    personalMeanScore: personalScored == 0
        ? null
        : personalSum / personalScored,
    scoredCount: personalScored,
  );
}
