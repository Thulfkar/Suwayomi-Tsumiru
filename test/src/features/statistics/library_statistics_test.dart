// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumiru/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:tsumiru/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:tsumiru/src/features/statistics/domain/library_statistics.dart';
import 'package:tsumiru/src/graphql/__generated__/schema.graphql.dart';

MangaDto _manga(
  int id, {
  int total = 10,
  int unread = 0,
  int downloaded = 0,
  Enum$MangaStatus status = Enum$MangaStatus.ONGOING,
  Enum$UpdateStrategy strategy = Enum$UpdateStrategy.ALWAYS_UPDATE,
  String sourceId = '1',
  List<(int trackerId, double score)> tracks = const [],
  String? personalScore,
}) => Fragment$MangaDto(
  id: id,
  title: 'Series $id',
  chapters: Fragment$MangaDto$chapters(totalCount: total),
  genre: const [],
  initialized: true,
  meta: [
    if (personalScore != null)
      Fragment$MangaDto$meta(key: 'flutter_score', value: personalScore),
  ],
  sourceId: sourceId,
  status: status,
  categories: Fragment$MangaDto$categories(nodes: const []),
  trackRecords: Fragment$MangaDto$trackRecords(
    nodes: [
      for (final (i, (trackerId, score)) in tracks.indexed)
        Fragment$MangaDto$trackRecords$nodes(
          id: id * 10 + i,
          trackerId: trackerId,
          remoteId: '$id',
          status: 1,
          score: score,
          title: 'Series $id',
        ),
    ],
  ),
  updateStrategy: strategy,
  url: '/manga/$id',
  user: Fragment$MangaDto$user(
    bookmarkCount: 0,
    downloadCount: downloaded,
    inLibrary: true,
    inLibraryAt: '0',
    unreadCount: unread,
  ),
);

void main() {
  test('empty library has zeros and no mean scores', () {
    final stats = computeLibraryStatistics(const []);
    expect(stats.libraryCount, 0);
    expect(stats.totalChapterCount, 0);
    expect(stats.trackerMeanScore, isNull);
    expect(stats.personalMeanScore, isNull);
  });

  test('counts titles and chapters like Mihon', () {
    final stats = computeLibraryStatistics([
      // Finished and fully read: completed and started.
      _manga(1, unread: 0, downloaded: 4, status: Enum$MangaStatus.COMPLETED),
      // Finished but unread chapters left: not completed.
      _manga(2, unread: 3, status: Enum$MangaStatus.PUBLISHING_FINISHED),
      // Untouched, excluded from global update, from the Local source.
      _manga(
        3,
        total: 5,
        unread: 5,
        downloaded: 5,
        strategy: Enum$UpdateStrategy.ONLY_FETCH_ONCE,
        sourceId: '0',
      ),
    ]);
    expect(stats.libraryCount, 3);
    expect(stats.completedCount, 1);
    expect(stats.unreadChapterCount, 8);
    expect(stats.globalUpdateCount, 2);
    expect(stats.startedCount, 2);
    expect(stats.localCount, 1);
    expect(stats.totalChapterCount, 25);
    expect(stats.readChapterCount, 17);
    expect(stats.downloadedChapterCount, 9);
  });

  test('tracker scores are put on a 10-point scale per series', () {
    final stats = computeLibraryStatistics(
      [
        // AniList-style 100-point 80 => 8, plus a 10-point 6 => series mean 7.
        _manga(1, tracks: [(1, 80), (2, 6)]),
        // 5-point 5 => 10.
        _manga(2, tracks: [(3, 5)]),
        // Tracked but unscored: counted as tracked, left out of the mean.
        _manga(3, tracks: [(2, 0)]),
        _manga(4),
      ],
      trackerScales: const {1: 100, 2: 10, 3: 5},
    );
    expect(stats.trackedCount, 3);
    expect(stats.trackersUsedCount, 3);
    expect(stats.trackerMeanScore, closeTo(8.5, 1e-9));
  });

  test('personal scores average only rated series', () {
    final stats = computeLibraryStatistics([
      _manga(1, personalScore: '7.5'),
      _manga(2, personalScore: '9'),
      _manga(3),
    ]);
    expect(stats.scoredCount, 2);
    expect(stats.personalMeanScore, closeTo(8.25, 1e-9));
  });
}
