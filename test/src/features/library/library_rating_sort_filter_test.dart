// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumiru/src/constants/enum.dart';
import 'package:tsumiru/src/features/library/presentation/library/controller/library_controller.dart';
import 'package:tsumiru/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:tsumiru/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:tsumiru/src/graphql/__generated__/schema.graphql.dart';

MangaDto _manga(int id, {int? rating, String? score}) => Fragment$MangaDto(
  id: id,
  title: 'M$id',
  chapters: Fragment$MangaDto$chapters(totalCount: 0),
  genre: const [],
  initialized: true,
  meta: [
    if (rating != null)
      Fragment$MangaDto$meta(key: 'flutter_rating', value: '$rating'),
    if (score != null)
      Fragment$MangaDto$meta(key: 'flutter_score', value: score),
  ],
  sourceId: '1',
  status: Enum$MangaStatus.ONGOING,
  categories: Fragment$MangaDto$categories(nodes: const []),
  trackRecords: Fragment$MangaDto$trackRecords(nodes: const []),
  updateStrategy: Enum$UpdateStrategy.ALWAYS_UPDATE,
  url: '/manga/$id',
  user: Fragment$MangaDto$user(
    bookmarkCount: 0,
    downloadCount: 0,
    inLibrary: true,
    inLibraryAt: '0',
    unreadCount: 0,
  ),
);

List<MangaDto> _run(
  List<MangaDto> input, {
  MangaSort sort = MangaSort.alphabetical,
  bool asc = true,
  int minRating = 0,
}) => applyLibraryFilterSort(
  input,
  query: null,
  mangaFilterUnread: null,
  mangaFilterDownloaded: null,
  mangaFilterCompleted: null,
  mangaFilterStarted: null,
  mangaFilterBookmarked: null,
  mangaFilterOffline: null,
  offlineMangaIds: const {},
  mangaFilterLewd: null,
  mangaFilterMinRating: minRating,
  filterCategories: false,
  filterCategoriesInclude: const {},
  filterCategoriesExclude: const {},
  filterTags: false,
  filterTagsInclude: const {},
  filterTagsExclude: const {},
  sortedBy: sort,
  sortedDirection: asc,
);

void main() {
  final items = [
    _manga(1, rating: 5),
    _manga(2, rating: 2),
    _manga(3), // unrated → 0
  ];

  test('sort by rating: ascending unrated-first, descending highest-first', () {
    expect(_run(items, sort: MangaSort.rating, asc: true).map((m) => m.id), [
      3,
      2,
      1,
    ]);
    expect(_run(items, sort: MangaSort.rating, asc: false).map((m) => m.id), [
      1,
      2,
      3,
    ]);
  });

  test('minimum-rating filter excludes lower-rated and unrated', () {
    // Minimums are out of 10; legacy 5 and 2 stars read as 10 and 4.
    expect(_run(items, minRating: 6).map((m) => m.id), [1]);
    expect(_run(items, minRating: 4).map((m) => m.id), unorderedEquals([1, 2]));
  });

  test('scores out of 10 sort and filter alongside legacy stars', () {
    final mixed = [
      _manga(1, rating: 4), // 8/10 from stars
      _manga(2, rating: 4, score: '7.5'), // the score wins over stars
      _manga(3, score: '9'),
    ];
    expect(_run(mixed, sort: MangaSort.rating, asc: false).map((m) => m.id), [
      3,
      1,
      2,
    ]);
    expect(_run(mixed, minRating: 8).map((m) => m.id), unorderedEquals([1, 3]));
  });
}
