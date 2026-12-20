// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumiru/src/features/tracking/panelfall/domain/panelfall_models.dart';
import 'package:tsumiru/src/features/tracking/panelfall/domain/panelfall_sync.dart';

void main() {
  group('highestReadChapter', () {
    test('takes the highest whole chapter', () {
      expect(highestReadChapter([1, 2, 12.5, 3]), 12);
    });

    test('ignores unnumbered and invalid chapters', () {
      expect(highestReadChapter([-1, 0, double.nan]), isNull);
      expect(highestReadChapter(const []), isNull);
    });
  });

  group('progressUpdateFor', () {
    test('new series moves to Reading with the chapter', () {
      final update = progressUpdateFor(readChapter: 5, current: null);
      expect(update?.chapter, 5);
      expect(update?.shelf, PanelfallShelf.reading);
    });

    test('Want to read moves to Reading', () {
      final update = progressUpdateFor(
        readChapter: 1,
        current: const PanelfallEntry(seriesId: 's', shelf: PanelfallShelf.plan),
      );
      expect(update?.shelf, PanelfallShelf.reading);
    });

    test('keeps other shelves and only moves forward', () {
      const entry = PanelfallEntry(
        seriesId: 's',
        shelf: PanelfallShelf.marinating,
        chapter: 10,
      );
      expect(progressUpdateFor(readChapter: 10, current: entry), isNull);
      expect(progressUpdateFor(readChapter: 9, current: entry), isNull);
      final update = progressUpdateFor(readChapter: 11, current: entry);
      expect(update?.chapter, 11);
      expect(update?.shelf, isNull);
    });
  });

  test('panelfallRefsFromTrackers picks AniList and MAL ids', () {
    expect(
      panelfallRefsFromTrackers([
        (trackerName: 'AniList', remoteId: '123'),
        (trackerName: 'MyAnimeList', remoteId: '456'),
        (trackerName: 'Kitsu', remoteId: '789'),
        (trackerName: 'AniList', remoteId: '0'),
        (trackerName: 'MyAnimeList', remoteId: 'abc'),
      ]),
      ['anilist:123', 'mal:456'],
    );
  });
}
